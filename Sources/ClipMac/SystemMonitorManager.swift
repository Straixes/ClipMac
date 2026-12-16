import Foundation
import Combine
import Darwin
import IOKit.ps

struct SystemMetricsSnapshot {
    var cpuPercent: Double = 0
    var memoryUsedBytes: UInt64 = 0
    var memoryTotalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var diskUsedBytes: UInt64 = 0
    var diskTotalBytes: UInt64 = 1
    var batteryPercent: Int? = nil
    var isCharging: Bool = false
    var downloadBytesPerSec: Double = 0
    var uploadBytesPerSec: Double = 0

    var memoryPercent: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return min(100.0, (Double(memoryUsedBytes) / Double(memoryTotalBytes)) * 100.0)
    }

    var diskPercent: Double {
        guard diskTotalBytes > 0 else { return 0 }
        return min(100.0, (Double(diskUsedBytes) / Double(diskTotalBytes)) * 100.0)
    }
}

final class SystemMonitorManager: ObservableObject {
    static let shared = SystemMonitorManager()

    @Published private(set) var snapshot = SystemMetricsSnapshot()

    @Published var showInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showInMenuBar, forKey: "sysMonitor.showInMenuBar")
            updatePollingState()
            onMenuBarDisplayChanged?()
        }
    }

    var onMenuBarDisplayChanged: (() -> Void)?

    private var isHubVisible: Bool = false
    private var isModuleEnabled: Bool = true
    private var timer: Timer?

    // Previous CPU ticks for delta calculation
    private var prevUserTicks: UInt64 = 0
    private var prevSystemTicks: UInt64 = 0
    private var prevIdleTicks: UInt64 = 0
    private var prevNiceTicks: UInt64 = 0
    private var hasPrevCPU: Bool = false

    // Previous network counters for speed calculation
    private var prevNetRxBytes: UInt64 = 0
    private var prevNetTxBytes: UInt64 = 0
    private var prevNetSampleTime: TimeInterval = 0

    // Throttle disk check (disk rarely changes second-to-second)
    private var lastDiskCheckTime: TimeInterval = 0

    private init() {
        self.showInMenuBar = UserDefaults.standard.bool(forKey: "sysMonitor.showInMenuBar")
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        updatePollingState()
        onMenuBarDisplayChanged?()
    }

    func setHubVisible(_ visible: Bool) {
        isHubVisible = visible
        updatePollingState()
    }

    var menuBarCompactText: String? {
        guard isModuleEnabled && showInMenuBar else { return nil }
        let cpu = Int(round(snapshot.cpuPercent))
        let ram = Int(round(snapshot.memoryPercent))
        return "\(cpu)% • \(ram)%"
    }

    private func updatePollingState() {
        timer?.invalidate()
        timer = nil

        guard isModuleEnabled && (isHubVisible || showInMenuBar) else {
            // 0% CPU en arrière-plan quand le Hub est fermé et l'affichage barre désactivé
            hasPrevCPU = false
            prevNetSampleTime = 0
            return
        }

        // Premier échantillonnage immédiat + micro-relevé à 180 ms pour afficher le vrai delta CPU/Réseau sans attendre 2 s
        let needsWarmupDelta = !hasPrevCPU
        refreshMetrics()
        if needsWarmupDelta {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self = self, self.isModuleEnabled && (self.isHubVisible || self.showInMenuBar) else { return }
                self.refreshMetrics()
            }
        }

        let interval: TimeInterval = isHubVisible ? 2.0 : 3.5
        let newTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refreshMetrics()
        }
        newTimer.tolerance = isHubVisible ? 0.3 : 0.8
        timer = newTimer
    }

    func refreshMetrics() {
        var next = snapshot
        next.cpuPercent = readCPUUsage()

        let mem = readMemoryUsage()
        next.memoryUsedBytes = mem.used
        next.memoryTotalBytes = mem.total

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDiskCheckTime > 15.0 || next.diskTotalBytes <= 1 {
            let disk = readDiskUsage()
            next.diskUsedBytes = disk.used
            next.diskTotalBytes = disk.total
            lastDiskCheckTime = now
        }

        let batt = readBatteryInfo()
        next.batteryPercent = batt.percent
        next.isCharging = batt.isCharging

        let net = readNetworkThroughput(now: now)
        next.downloadBytesPerSec = net.downPerSec
        next.uploadBytesPerSec = net.upPerSec

        snapshot = next
        if showInMenuBar {
            onMenuBarDisplayChanged?()
        }
    }

    // MARK: - Native Mach / Darwin / IOKit Readers

    private func readCPUUsage() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )

        guard kr == KERN_SUCCESS, let info = cpuInfo else {
            return snapshot.cpuPercent
        }

        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalIdle: UInt64 = 0
        var totalNice: UInt64 = 0

        for i in 0..<Int(numCPUs) {
            let base = Int(CPU_STATE_MAX) * i
            totalUser += UInt64(max(0, info[base + Int(CPU_STATE_USER)]))
            totalSystem += UInt64(max(0, info[base + Int(CPU_STATE_SYSTEM)]))
            totalIdle += UInt64(max(0, info[base + Int(CPU_STATE_IDLE)]))
            totalNice += UInt64(max(0, info[base + Int(CPU_STATE_NICE)]))
        }

        defer {
            prevUserTicks = totalUser
            prevSystemTicks = totalSystem
            prevIdleTicks = totalIdle
            prevNiceTicks = totalNice
            hasPrevCPU = true
        }

        guard hasPrevCPU else { return snapshot.cpuPercent }

        let dUser = totalUser >= prevUserTicks ? totalUser - prevUserTicks : 0
        let dSys = totalSystem >= prevSystemTicks ? totalSystem - prevSystemTicks : 0
        let dIdle = totalIdle >= prevIdleTicks ? totalIdle - prevIdleTicks : 0
        let dNice = totalNice >= prevNiceTicks ? totalNice - prevNiceTicks : 0

        let totalTicks = dUser + dSys + dIdle + dNice
        guard totalTicks > 0 else { return 0 }

        let busy = Double(dUser + dSys + dNice)
        return min(100.0, max(0.0, (busy / Double(totalTicks)) * 100.0))
    }

    private func readMemoryUsage() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return (0, total)
        }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let pSize = UInt64(pageSize > 0 ? pageSize : 16384)

        // Formule alignée sur le Moniteur d'activité macOS (App Memory + Wired + Compressed)
        let internalPages = UInt64(stats.internal_page_count)
        let purgeablePages = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : UInt64(stats.active_count)
        let wiredPages = UInt64(stats.wire_count)
        let compressedPages = UInt64(stats.compressor_page_count)

        let used = min(total, (appPages + wiredPages + compressedPages) * pSize)
        return (used, total)
    }

    private func readDiskUsage() -> (used: UInt64, total: UInt64) {
        let rootURL = URL(fileURLWithPath: "/")
        if let values = try? rootURL.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]),
           let total = values.volumeTotalCapacity,
           let avail = values.volumeAvailableCapacityForImportantUsage {
            let t = UInt64(max(1, total))
            let a = UInt64(max(0, avail))
            let used = t > a ? (t - a) : 0
            return (used, t)
        }
        return (0, 1)
    }

    private func readBatteryInfo() -> (percent: Int?, isCharging: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return (nil, false)
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc[kIOPSTypeKey as String] as? String,
               type == (kIOPSInternalBatteryType as String),
               let cur = desc[kIOPSCurrentCapacityKey as String] as? Int,
               let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
               maxCap > 0 {
                let pct = Int(round((Double(cur) / Double(maxCap)) * 100.0))
                let powerState = desc[kIOPSPowerSourceStateKey as String] as? String
                let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? (powerState == (kIOPSACPowerValue as String))
                return (pct, charging)
            }
        }
        return (nil, false)
    }

    private func readNetworkThroughput(now: TimeInterval) -> (downPerSec: Double, upPerSec: Double) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return (0, 0)
        }
        defer { freeifaddrs(firstAddr) }

        var rxTotal: UInt64 = 0
        var txTotal: UInt64 = 0

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback,
               let sa = addr.pointee.ifa_addr,
               sa.pointee.sa_family == UInt8(AF_LINK),
               let data = addr.pointee.ifa_data {
                let netData = data.assumingMemoryBound(to: if_data.self).pointee
                rxTotal &+= UInt64(netData.ifi_ibytes)
                txTotal &+= UInt64(netData.ifi_obytes)
            }
            cursor = addr.pointee.ifa_next
        }

        defer {
            prevNetRxBytes = rxTotal
            prevNetTxBytes = txTotal
            prevNetSampleTime = now
        }

        guard prevNetSampleTime > 0 else { return (0, 0) }
        let dt = now - prevNetSampleTime
        guard dt > 0.2 else { return (snapshot.downloadBytesPerSec, snapshot.uploadBytesPerSec) }

        let dRx = rxTotal >= prevNetRxBytes ? Double(rxTotal - prevNetRxBytes) : 0
        let dTx = txTotal >= prevNetTxBytes ? Double(txTotal - prevNetTxBytes) : 0
        return (dRx / dt, dTx / dt)
    }

    // MARK: - Formatting Helpers

    static func formatGigabytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 100 {
            return String(format: "%.0f Go", gb)
        }
        return String(format: "%.1f Go", gb)
    }

    static func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 {
            return "0 Ko/s"
        }
        let kb = bytesPerSec / 1024.0
        if kb < 1024 {
            return String(format: "%.0f Ko/s", kb)
        }
        let mb = kb / 1024.0
        return String(format: "%.1f Mo/s", mb)
    }
}
