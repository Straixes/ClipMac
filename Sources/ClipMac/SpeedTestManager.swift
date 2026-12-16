import Foundation
import AppKit
import Combine

struct SpeedTestResult: Codable, Equatable {
    let downloadMbps: Double
    let uploadMbps: Double
    let pingMs: Double?
    let rpm: Int?
    let interfaceName: String?
    let testedAt: Date

    var formattedDownload: String {
        Self.formatMbps(downloadMbps)
    }

    var formattedUpload: String {
        Self.formatMbps(uploadMbps)
    }

    var formattedPing: String {
        guard let p = pingMs else { return "—" }
        if p < 10 {
            return String(format: "%.1f ms", p)
        }
        return "\(Int(round(p))) ms"
    }

    var qualityLabel: String? {
        guard let r = rpm else { return nil }
        if r >= 1000 { return "Réactivité élevée" }
        if r >= 400 { return "Réactivité moyenne" }
        return "Réactivité faible"
    }

    var copyableSummary: String {
        var parts = ["↓ \(formattedDownload)", "↑ \(formattedUpload)"]
        if pingMs != nil {
            parts.append("Ping \(formattedPing)")
        }
        if let r = rpm {
            parts.append("\(r) RPM")
        }
        return parts.joined(separator: " · ")
    }

    static func formatMbps(_ mbps: Double) -> String {
        if mbps >= 1000 {
            return String(format: "%.2f Gbps", mbps / 1000.0)
        } else if mbps >= 100 {
            return String(format: "%.0f Mbps", mbps)
        } else {
            return String(format: "%.1f Mbps", mbps)
        }
    }
}

/// Lance l'outil natif Apple `networkQuality` à la demande (0 % CPU au repos) pour mesurer le débit et la latence.
final class SpeedTestManager: ObservableObject {
    static let shared = SpeedTestManager()

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var lastResult: SpeedTestResult? = nil
    @Published var errorMessage: String? = nil
    @Published var statusFeedback: String? = nil

    /// Mode séquentiel (-s) : mesure le débit crête download puis upload séparément ; false = test en charge simultané Apple
    @Published var sequentialMode: Bool {
        didSet {
            UserDefaults.standard.set(sequentialMode, forKey: "speedTest.sequentialMode")
        }
    }

    /// Mode rapide (-M 8) pour un résultat en ~8 s ; false = durée standard Apple (~12–15 s)
    @Published var fastMode: Bool {
        didSet {
            UserDefaults.standard.set(fastMode, forKey: "speedTest.fastMode")
        }
    }

    private var activeProcess: Process?
    private var elapsedTimer: Timer?
    private var feedbackWorkItem: DispatchWorkItem?
    private var isModuleEnabled: Bool = true
    private let resultStorageKey = "speedTest.lastResultJSON"

    private init() {
        self.sequentialMode = UserDefaults.standard.bool(forKey: "speedTest.sequentialMode")
        if UserDefaults.standard.object(forKey: "speedTest.fastMode") != nil {
            self.fastMode = UserDefaults.standard.bool(forKey: "speedTest.fastMode")
        } else {
            self.fastMode = true
        }
        loadPersistedResult()
    }

    deinit {
        cancel()
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled && isRunning {
            cancel()
        }
    }

    func toggleRun() {
        if isRunning {
            cancel()
        } else {
            startTest()
        }
    }

    func startTest() {
        guard isModuleEnabled, !isRunning else { return }

        errorMessage = nil
        statusFeedback = nil
        isRunning = true
        elapsedSeconds = 0
        startElapsedTimer()

        let useSequential = sequentialMode
        let useFast = fastMode

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
            var args = ["-c"]
            if useSequential {
                args.append("-s")
            }
            if useFast {
                args.append(contentsOf: ["-M", "8"])
            }
            proc.arguments = args

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            DispatchQueue.main.async {
                self.activeProcess = proc
            }

            do {
                try proc.run()
            } catch {
                DispatchQueue.main.async {
                    self.finishRunning()
                    self.errorMessage = "Impossible de lancer networkQuality"
                }
                return
            }

            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()

            let wasTerminatedByCancel = (proc.terminationReason == .uncaughtSignal)

            DispatchQueue.main.async {
                self.finishRunning()

                if wasTerminatedByCancel {
                    self.postFeedback("Test annulé")
                    return
                }

                if let parsed = Self.parseNetworkQualityJSON(outData) {
                    self.lastResult = parsed
                    self.persistResult(parsed)
                    self.errorMessage = nil
                    self.postFeedback("Terminé")
                } else {
                    let errStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if !errStr.isEmpty && errStr.lowercased().contains("network") {
                        self.errorMessage = "Connexion réseau indisponible"
                    } else {
                        self.errorMessage = "Échec du test (vérifie ta connexion)"
                    }
                }
            }
        }
    }

    func cancel() {
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
        finishRunning()
    }

    func copyLastResult() {
        guard let res = lastResult else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(res.copyableSummary, forType: .string)
        postFeedback("Copié")
        CutToastHUDController.shared.show(message: "Débit copié : \(res.copyableSummary)", symbolName: "gauge.with.dots.needle.67percent", duration: 1.6)
    }

    // MARK: - Helpers

    private func startElapsedTimer() {
        stopElapsedTimer()
        let t = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.elapsedSeconds += 1
        }
        t.tolerance = 0.2
        elapsedTimer = t
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    private func finishRunning() {
        stopElapsedTimer()
        activeProcess = nil
        isRunning = false
    }

    private func postFeedback(_ message: String) {
        feedbackWorkItem?.cancel()
        statusFeedback = message
        let work = DispatchWorkItem { [weak self] in
            self?.statusFeedback = nil
        }
        feedbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    private func persistResult(_ result: SpeedTestResult) {
        if let encoded = try? JSONEncoder().encode(result) {
            UserDefaults.standard.set(encoded, forKey: resultStorageKey)
        }
    }

    private func loadPersistedResult() {
        if let data = UserDefaults.standard.data(forKey: resultStorageKey),
           let decoded = try? JSONDecoder().decode(SpeedTestResult.self, from: data) {
            self.lastResult = decoded
        }
    }

    /// Parse le JSON renvoyé par `/usr/bin/networkQuality -c` (compatible macOS 12 → 27+)
    private static func parseNetworkQualityJSON(_ data: Data) -> SpeedTestResult? {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let dlBits = (json["dl_throughput"] as? NSNumber)?.doubleValue
        let ulBits = (json["ul_throughput"] as? NSNumber)?.doubleValue
        guard let dl = dlBits, let ul = ulBits, (dl > 0 || ul > 0) else {
            return nil
        }

        let dlMbps = dl / 1_000_000.0
        let ulMbps = ul / 1_000_000.0

        // Latence de base (base_rtt en ms sur macOS 13+)
        var pingMs: Double? = (json["base_rtt"] as? NSNumber)?.doubleValue

        // Réactivité (RPM) : clé globale `responsiveness` ou moyenne `dl_responsiveness` / `ul_responsiveness`
        var rpmVal: Int? = nil
        if let r = (json["responsiveness"] as? NSNumber)?.doubleValue, r > 0 {
            rpmVal = Int(round(r))
        } else {
            let dlR = (json["dl_responsiveness"] as? NSNumber)?.doubleValue
            let ulR = (json["ul_responsiveness"] as? NSNumber)?.doubleValue
            let vals = [dlR, ulR].compactMap { $0 }.filter { $0 > 0 }
            if !vals.isEmpty {
                rpmVal = Int(round(vals.reduce(0, +) / Double(vals.count)))
            }
        }

        if pingMs == nil, let r = rpmVal, r > 0 {
            pingMs = 60_000.0 / Double(r)
        }

        let iface = json["interface_name"] as? String

        return SpeedTestResult(
            downloadMbps: dlMbps,
            uploadMbps: ulMbps,
            pingMs: pingMs,
            rpm: rpmVal,
            interfaceName: iface,
            testedAt: Date()
        )
    }
}
