import Foundation
import Combine
import IOKit.pwr_mgt

enum KeepAwakeDuration: Int, CaseIterable, Identifiable {
    case min15 = 900
    case min30 = 1800
    case hour1 = 3600
    case hour2 = 7200
    case indefinite = 0

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .min15: return "15m"
        case .min30: return "30m"
        case .hour1: return "1h"
        case .hour2: return "2h"
        case .indefinite: return "∞"
        }
    }

    var menuLabel: String {
        switch self {
        case .min15: return "Pendant 15 minutes"
        case .min30: return "Pendant 30 minutes"
        case .hour1: return "Pendant 1 heure"
        case .hour2: return "Pendant 2 heures"
        case .indefinite: return "Indéfiniment"
        }
    }
}

final class KeepAwakeManager: ObservableObject {
    static let shared = KeepAwakeManager()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var activeDuration: KeepAwakeDuration = .indefinite
    @Published private(set) var remainingSeconds: Int? = nil

    /// true = empêche aussi l'écran de s'éteindre ; false = garde le système éveillé mais autorise l'écran à s'éteindre
    @Published var keepDisplayAwake: Bool {
        didSet {
            UserDefaults.standard.set(keepDisplayAwake, forKey: "keepAwake.keepDisplayAwake")
            if isActive {
                refreshAssertion()
            }
        }
    }

    var onStateChanged: (() -> Void)?

    private var assertionID: IOPMAssertionID = IOPMAssertionID(0)
    private var hasAssertion: Bool = false
    private var endDate: Date?
    private var countdownTimer: Timer?

    private init() {
        if UserDefaults.standard.object(forKey: "keepAwake.keepDisplayAwake") != nil {
            self.keepDisplayAwake = UserDefaults.standard.bool(forKey: "keepAwake.keepDisplayAwake")
        } else {
            self.keepDisplayAwake = true
        }
    }

    deinit {
        releaseAssertion()
    }

    var formattedRemaining: String {
        guard isActive else { return "Inactif" }
        guard let rem = remainingSeconds else { return "Actif (∞)" }
        let hours = rem / 3600
        let mins = (rem % 3600) / 60
        let secs = rem % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        } else if mins > 0 {
            return String(format: "%02d:%02d", mins, secs)
        } else {
            return "\(secs)s"
        }
    }

    func toggle() {
        if isActive {
            deactivate()
        } else {
            activate(duration: activeDuration)
        }
    }

    func activate(duration: KeepAwakeDuration) {
        stopCountdownTimer()
        activeDuration = duration

        if !acquireAssertion() {
            isActive = false
            remainingSeconds = nil
            onStateChanged?()
            return
        }

        isActive = true
        if duration == .indefinite {
            endDate = nil
            remainingSeconds = nil
        } else {
            let target = Date().addingTimeInterval(TimeInterval(duration.rawValue))
            endDate = target
            remainingSeconds = duration.rawValue
            startCountdownTimer()
        }

        onStateChanged?()
    }

    func deactivate() {
        stopCountdownTimer()
        releaseAssertion()
        isActive = false
        endDate = nil
        remainingSeconds = nil
        onStateChanged?()
    }

    private func refreshAssertion() {
        releaseAssertion()
        _ = acquireAssertion()
    }

    private func acquireAssertion() -> Bool {
        releaseAssertion()

        let assertionType: String = keepDisplayAwake
            ? (kIOPMAssertionTypePreventUserIdleDisplaySleep as String)
            : (kIOPMAssertionTypePreventUserIdleSystemSleep as String)

        let reason = "ClipMac Keep Awake actif" as CFString
        var newID = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            assertionType as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &newID
        )

        if result == kIOReturnSuccess {
            assertionID = newID
            hasAssertion = true
            return true
        }
        return false
    }

    private func releaseAssertion() {
        if hasAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = IOPMAssertionID(0)
            hasAssertion = false
        }
    }

    private func startCountdownTimer() {
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickCountdown()
        }
        timer.tolerance = 0.3 // Permet au noyau macOS de regrouper les réveils CPU
        countdownTimer = timer
    }

    private func stopCountdownTimer() {
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    private func tickCountdown() {
        guard let end = endDate else {
            stopCountdownTimer()
            return
        }
        let left = Int(ceil(end.timeIntervalSinceNow))
        if left <= 0 {
            deactivate()
        } else {
            remainingSeconds = left
            // Met à jour la barre de menus uniquement quand la minute change si besoin
            if left % 30 == 0 {
                onStateChanged?()
            }
        }
    }
}
