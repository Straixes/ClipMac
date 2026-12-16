import Foundation
import AVFoundation
import Combine

enum AmbientSoundType: String, CaseIterable, Identifiable {
    case rain
    case brown
    case pink
    case ocean

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .rain: return "Pluie"
        case .brown: return "Brun"
        case .pink: return "Rose"
        case .ocean: return "Océan"
        }
    }

    var fullLabel: String {
        switch self {
        case .rain: return "Pluie douce"
        case .brown: return "Bruit brun"
        case .pink: return "Bruit rose"
        case .ocean: return "Vagues & océan"
        }
    }

    var modeCode: Int32 {
        switch self {
        case .rain: return 0
        case .brown: return 1
        case .pink: return 2
        case .ocean: return 3
        }
    }
}

enum AmbientTimerDuration: Int, CaseIterable, Identifiable {
    case none = 0
    case min15 = 900
    case min30 = 1800
    case hour1 = 3600

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: return "Sans limite"
        case .min15: return "15 minutes"
        case .min30: return "30 minutes"
        case .hour1: return "1 heure"
        }
    }
}

/// État DSP temps réel lu uniquement depuis le thread audio (zéro allocation, zéro verrou bloquant).
private final class AmbientDSPState {
    // Générateur pseudo-aléatoire rapide xorshift64* indépendant par canal (stéréo naturelle)
    var rngL: UInt64 = 0x9E3779B97F4A7C15
    var rngR: UInt64 = 0xD1B54A32D192ED03

    // Intégrateurs bruit brun (stéréo) + passe-bas doux
    var brownL: Float = 0
    var brownR: Float = 0
    var brownLpL: Float = 0
    var brownLpR: Float = 0

    // Filtre bruit rose Paul Kellet 7 pôles (stéréo)
    var p0L: Float = 0; var p1L: Float = 0; var p2L: Float = 0; var p3L: Float = 0; var p4L: Float = 0; var p5L: Float = 0; var p6L: Float = 0
    var p0R: Float = 0; var p1R: Float = 0; var p2R: Float = 0; var p3R: Float = 0; var p4R: Float = 0; var p5R: Float = 0; var p6R: Float = 0
    var pinkLpL: Float = 0
    var pinkLpR: Float = 0

    // Couche pluie (base + gouttelettes aléatoires panoramiquées)
    var rainLpL: Float = 0
    var rainLpR: Float = 0
    var dropEnvL: Float = 0
    var dropEnvR: Float = 0
    var dropLpL: Float = 0
    var dropLpR: Float = 0

    // Phases LFO lentes pour les vagues de l'océan
    var wavePhase1: Double = 0
    var wavePhase2: Double = 1.7
    var wavePhaseStereo: Double = 0.6

    // Paramètres lissés (anti-clic lors du démarrage, changement de son ou volume)
    var currentGain: Float = 0
    var targetGain: Float = 0
    var mode: Int32 = 0
    var sampleRate: Double = 44100.0

    @inline(__always)
    func nextWhite(left: Bool) -> Float {
        var x = left ? rngL : rngR
        x ^= x >> 12
        x ^= x << 25
        x ^= x >> 27
        if left { rngL = x } else { rngR = x }
        let mixed = x &* 0x2545F4914F6CDD1D
        let norm = Float(mixed >> 40) * (1.0 / 16777216.0)
        return (norm * 2.0) - 1.0
    }

    @inline(__always)
    func nextPink(white: Float, left: Bool) -> Float {
        if left {
            p0L = 0.99886 * p0L + white * 0.0555179
            p1L = 0.99332 * p1L + white * 0.0750759
            p2L = 0.96900 * p2L + white * 0.1538520
            p3L = 0.86650 * p3L + white * 0.3104856
            p4L = 0.55000 * p4L + white * 0.5329522
            p5L = -0.7616 * p5L - white * 0.0168980
            let pink = (p0L + p1L + p2L + p3L + p4L + p5L + p6L + white * 0.5362) * 0.11
            p6L = white * 0.115926
            return pink
        } else {
            p0R = 0.99886 * p0R + white * 0.0555179
            p1R = 0.99332 * p1R + white * 0.0750759
            p2R = 0.96900 * p2R + white * 0.1538520
            p3R = 0.86650 * p3R + white * 0.3104856
            p4R = 0.55000 * p4R + white * 0.5329522
            p5R = -0.7616 * p5R - white * 0.0168980
            let pink = (p0R + p1R + p2R + p3R + p4R + p5R + p6R + white * 0.5362) * 0.11
            p6R = white * 0.115926
            return pink
        }
    }

    @inline(__always)
    func renderSample() -> (Float, Float) {
        let wL = nextWhite(left: true)
        let wR = nextWhite(left: false)

        // Lissage du gain (~120 ms) pour un fondu totalement dépourvu de clics
        let coeff: Float = 0.0006
        currentGain += (targetGain - currentGain) * coeff

        if currentGain < 0.00005 && targetGain == 0 {
            currentGain = 0
            return (0, 0)
        }

        let activeMode = mode
        var outL: Float = 0
        var outR: Float = 0

        switch activeMode {
        case 1: // Bruit brun profond et chaleureux
            brownL = (brownL + 0.022 * wL) / 1.022
            brownR = (brownR + 0.022 * wR) / 1.022
            brownLpL += 0.14 * (brownL - brownLpL)
            brownLpR += 0.14 * (brownR - brownLpR)
            // Léger couplage stéréo pour une sensation enveloppante naturelle
            outL = (brownLpL * 0.82 + brownLpR * 0.18) * 3.1
            outR = (brownLpR * 0.82 + brownLpL * 0.18) * 3.1

        case 2: // Bruit rose soyeux (adouci dans les aigus)
            let pkL = nextPink(white: wL, left: true)
            let pkR = nextPink(white: wR, left: false)
            pinkLpL += 0.34 * (pkL - pinkLpL)
            pinkLpR += 0.34 * (pkR - pinkLpR)
            outL = pinkLpL * 0.95
            outR = pinkLpR * 0.95

        case 3: // Océan / Vagues lentes stéréo
            let dt = 1.0 / max(8000.0, sampleRate)
            wavePhase1 += dt * 0.115 * 2.0 * .pi
            wavePhase2 += dt * 0.071 * 2.0 * .pi
            wavePhaseStereo += dt * 0.043 * 2.0 * .pi
            if wavePhase1 > 2.0 * .pi { wavePhase1 -= 2.0 * .pi }
            if wavePhase2 > 2.0 * .pi { wavePhase2 -= 2.0 * .pi }
            if wavePhaseStereo > 2.0 * .pi { wavePhaseStereo -= 2.0 * .pi }

            let envBase = Float(0.55 + 0.30 * sin(wavePhase1) + 0.15 * sin(wavePhase2))
            let panShift = Float(0.14 * sin(wavePhaseStereo))
            let envL = max(0.15, envBase + panShift)
            let envR = max(0.15, envBase - panShift)

            brownL = (brownL + 0.028 * wL) / 1.028
            brownR = (brownR + 0.028 * wR) / 1.028
            let pkL = nextPink(white: wL, left: true)
            let pkR = nextPink(white: wR, left: false)

            // Crête d'écume (bruit rose) qui monte quand la vague gonfle + houle grave (bruit brun)
            let foamGainL = max(0, (envL - 0.45) * 1.1)
            let foamGainR = max(0, (envR - 0.45) * 1.1)
            pinkLpL += 0.24 * (pkL - pinkLpL)
            pinkLpR += 0.24 * (pkR - pinkLpR)

            outL = (brownL * 2.4 * envL) + (pinkLpL * 0.65 * foamGainL)
            outR = (brownR * 2.4 * envR) + (pinkLpR * 0.65 * foamGainR)

        default: // 0 : Pluie douce (nappe régulière + micro-gouttes stéréo aléatoires)
            let pkL = nextPink(white: wL, left: true)
            let pkR = nextPink(white: wR, left: false)
            brownL = (brownL + 0.03 * wL) / 1.03
            brownR = (brownR + 0.03 * wR) / 1.03

            rainLpL += 0.28 * (pkL - rainLpL)
            rainLpR += 0.28 * (pkR - rainLpR)

            // Déclenchement très doux et espacé de gouttelettes stéréo
            if wL > 0.9965 && dropEnvL < 0.05 {
                dropEnvL = 0.28 + abs(wR) * 0.35
            }
            if wR > 0.9965 && dropEnvR < 0.05 {
                dropEnvR = 0.28 + abs(wL) * 0.35
            }
            dropEnvL *= 0.9935
            dropEnvR *= 0.9935

            dropLpL += 0.38 * ((wL * dropEnvL) - dropLpL)
            dropLpR += 0.38 * ((wR * dropEnvR) - dropLpR)

            outL = (rainLpL * 0.68) + (brownL * 0.95) + (dropLpL * 0.42)
            outR = (rainLpR * 0.68) + (brownR * 0.95) + (dropLpR * 0.42)
        }

        // Saturation douce (tanh) pour éviter tout écrêtage
        let finalL = tanh(outL * currentGain)
        let finalR = tanh(outR * currentGain)
        return (finalL, finalR)
    }
}

/// Synthétiseur de bruit de fond anti-distraction (100 % hors-ligne, AVAudioEngine, 0 % CPU à l'arrêt).
final class AmbientSoundManager: ObservableObject {
    static let shared = AmbientSoundManager()

    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var activeSound: AmbientSoundType {
        didSet {
            UserDefaults.standard.set(activeSound.rawValue, forKey: "ambientSound.lastSound")
        }
    }
    @Published var volume: Double {
        didSet {
            let clamped = min(1.0, max(0.02, volume))
            UserDefaults.standard.set(clamped, forKey: "ambientSound.volume")
            if isPlaying {
                dspState.targetGain = Float(clamped * clamped * 0.68)
            }
        }
    }
    @Published var autoStopDuration: AmbientTimerDuration {
        didSet {
            UserDefaults.standard.set(autoStopDuration.rawValue, forKey: "ambientSound.autoStop")
            if isPlaying {
                scheduleAutoStopIfNeeded()
            }
        }
    }
    @Published private(set) var remainingSeconds: Int? = nil

    var onStateChanged: (() -> Void)?

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private let dspState = AmbientDSPState()
    private var stopWorkItem: DispatchWorkItem?
    private var countdownTimer: Timer?
    private var endDate: Date?
    private var configObserver: NSObjectProtocol?
    private var isModuleEnabled: Bool = true

    var formattedRemaining: String? {
        guard isPlaying, let rem = remainingSeconds else { return nil }
        let mins = rem / 60
        let secs = rem % 60
        if mins > 0 {
            return String(format: "%d:%02d", mins, secs)
        }
        return "\(secs)s"
    }

    private init() {
        let savedSound = UserDefaults.standard.string(forKey: "ambientSound.lastSound") ?? AmbientSoundType.rain.rawValue
        self.activeSound = AmbientSoundType(rawValue: savedSound) ?? .rain

        if UserDefaults.standard.object(forKey: "ambientSound.volume") != nil {
            self.volume = min(1.0, max(0.05, UserDefaults.standard.double(forKey: "ambientSound.volume")))
        } else {
            self.volume = 0.55
        }

        let savedTimer = UserDefaults.standard.integer(forKey: "ambientSound.autoStop")
        self.autoStopDuration = AmbientTimerDuration(rawValue: savedTimer) ?? .none
    }

    deinit {
        stopImmediately()
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled && isPlaying {
            stop()
        }
    }

    func play(_ sound: AmbientSoundType) {
        guard isModuleEnabled else { return }
        stopWorkItem?.cancel()
        stopWorkItem = nil

        activeSound = sound
        dspState.mode = sound.modeCode
        let gain = Float(volume * volume * 0.68)
        dspState.targetGain = gain

        if isPlaying, let eng = engine, eng.isRunning {
            scheduleAutoStopIfNeeded()
            onStateChanged?()
            return
        }

        startEngine()
        if engine?.isRunning == true {
            isPlaying = true
            scheduleAutoStopIfNeeded()
            onStateChanged?()
        }
    }

    func toggle(_ sound: AmbientSoundType) {
        if isPlaying && activeSound == sound {
            stop()
        } else {
            play(sound)
        }
    }

    func stop() {
        stopCountdown()
        stopWorkItem?.cancel()
        dspState.targetGain = 0

        guard isPlaying else {
            teardownEngine()
            return
        }

        isPlaying = false
        onStateChanged?()

        // Laisse 180 ms au fondu de sortie pour éviter tout clic audio avant de couper le moteur
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isPlaying else { return }
            self.teardownEngine()
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    func stopImmediately() {
        stopCountdown()
        stopWorkItem?.cancel()
        stopWorkItem = nil
        dspState.targetGain = 0
        dspState.currentGain = 0
        isPlaying = false
        teardownEngine()
    }

    // MARK: - Moteur AVAudioEngine (reconnexion auto si changement de sortie AirPods / HP)

    private func startEngine() {
        teardownEngine()

        let eng = AVAudioEngine()
        let outputFormat = eng.outputNode.inputFormat(forBus: 0)
        let sr = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100.0
        dspState.sampleRate = sr

        guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2) else {
            return
        }

        let state = self.dspState
        let node = AVAudioSourceNode(format: stereoFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let ptrL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let ptrR = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                if let first = abl.first, let ptr = first.mData?.assumingMemoryBound(to: Float.self) {
                    for frame in 0..<Int(frameCount) {
                        let (l, r) = state.renderSample()
                        ptr[frame] = (l + r) * 0.5
                    }
                }
                return noErr
            }

            for frame in 0..<Int(frameCount) {
                let (l, r) = state.renderSample()
                ptrL[frame] = l
                ptrR[frame] = r
            }
            return noErr
        }

        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: stereoFormat)
        eng.mainMixerNode.outputVolume = 1.0

        do {
            try eng.start()
            self.engine = eng
            self.sourceNode = node
            installConfigChangeObserver(for: eng)
        } catch {
            teardownEngine()
        }
    }

    private func teardownEngine() {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
            configObserver = nil
        }
        if let eng = engine {
            eng.stop()
            if let node = sourceNode {
                eng.detach(node)
            }
        }
        sourceNode = nil
        engine = nil
    }

    private func installConfigChangeObserver(for eng: AVAudioEngine) {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: eng,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.isPlaying else { return }
            self.startEngine()
        }
    }

    // MARK: - Minuteur d'arrêt automatique optionnel

    private func scheduleAutoStopIfNeeded() {
        stopCountdown()
        guard autoStopDuration != .none else { return }

        let seconds = autoStopDuration.rawValue
        endDate = Date().addingTimeInterval(TimeInterval(seconds))
        remainingSeconds = seconds

        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, let end = self.endDate else { return }
            let left = Int(ceil(end.timeIntervalSinceNow))
            if left <= 0 {
                self.stop()
            } else {
                self.remainingSeconds = left
            }
        }
        timer.tolerance = 0.3
        countdownTimer = timer
    }

    private func stopCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        endDate = nil
        remainingSeconds = nil
    }
}
