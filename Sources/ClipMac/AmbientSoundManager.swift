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

// MARK: - Filtre Biquad Direct Form II Transposed (2e ordre, 0 clic, stable à fréquence variable)

private struct BiquadFilter {
    var b0: Float = 1
    var b1: Float = 0
    var b2: Float = 0
    var a1: Float = 0
    var a2: Float = 0
    var z1: Float = 0
    var z2: Float = 0

    mutating func setLowPass(cutoff: Double, q: Double = 0.7071, sampleRate: Double) {
        let sr = max(8000.0, sampleRate)
        let fc = max(30.0, min(cutoff, sr * 0.42))
        let w0 = 2.0 * .pi * fc / sr
        let cosW = cos(w0)
        let alpha = sin(w0) / (2.0 * max(0.25, q))
        let a0 = 1.0 + alpha
        b0 = Float(((1.0 - cosW) * 0.5) / a0)
        b1 = Float((1.0 - cosW) / a0)
        b2 = b0
        a1 = Float((-2.0 * cosW) / a0)
        a2 = Float((1.0 - alpha) / a0)
    }

    mutating func setHighPass(cutoff: Double, q: Double = 0.7071, sampleRate: Double) {
        let sr = max(8000.0, sampleRate)
        let fc = max(20.0, min(cutoff, sr * 0.42))
        let w0 = 2.0 * .pi * fc / sr
        let cosW = cos(w0)
        let alpha = sin(w0) / (2.0 * max(0.25, q))
        let a0 = 1.0 + alpha
        b0 = Float(((1.0 + cosW) * 0.5) / a0)
        b1 = Float((-(1.0 + cosW)) / a0)
        b2 = b0
        a1 = Float((-2.0 * cosW) / a0)
        a2 = Float((1.0 - alpha) / a0)
    }

    @inline(__always)
    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    mutating func reset() {
        z1 = 0
        z2 = 0
    }
}

/// Voix de gouttelette d'eau douce (bulle sinusoïdale amortie sans aucun grésillement)
private struct WaterDropVoice {
    var active: Bool = false
    var phase: Double = 0
    var freq: Double = 900
    var chirpRate: Double = 1.00004
    var env: Float = 0
    var attackProgress: Float = 0
    var decayFactor: Float = 0.9985
    var amplitude: Float = 0.03
    var panL: Float = 0.5
    var panR: Float = 0.5

    @inline(__always)
    mutating func trigger(freq: Double, amplitude: Float, pan: Float, sampleRate: Double) {
        self.active = true
        self.phase = 0
        self.freq = freq
        self.chirpRate = 1.0 + (220.0 / max(8000.0, sampleRate)) * 0.015
        self.env = 1.0
        self.attackProgress = 0
        // Décroissance douce (~28–45 ms)
        self.decayFactor = Float(exp(-1.0 / (0.032 * max(8000.0, sampleRate))))
        self.amplitude = amplitude
        let clampedPan = max(0.15, min(0.85, pan))
        self.panL = sqrt(1.0 - clampedPan)
        self.panR = sqrt(clampedPan)
    }

    @inline(__always)
    mutating func render(sampleRate: Double) -> (Float, Float) {
        guard active else { return (0, 0) }

        attackProgress = min(1.0, attackProgress + Float(1.0 / (0.0025 * max(8000.0, sampleRate))))
        env *= decayFactor
        if env < 0.001 {
            active = false
            return (0, 0)
        }

        phase += (2.0 * .pi * freq) / max(8000.0, sampleRate)
        if phase > 2.0 * .pi { phase -= 2.0 * .pi }
        freq = min(3200.0, freq * chirpRate)

        let s = Float(sin(phase)) * env * attackProgress * amplitude
        return (s * panL, s * panR)
    }
}

/// État DSP temps réel lu uniquement depuis le thread audio (zéro allocation, zéro verrou bloquant).
private final class AmbientDSPState {
    // Générateurs pseudo-aléatoires xorshift64* indépendants par canal
    var rngL: UInt64 = 0x9E3779B97F4A7C15
    var rngR: UInt64 = 0xD1B54A32D192ED03
    var rngDrop: UInt64 = 0xA24BAED4963EE407

    // Filtres bruit rose Paul Kellet (stéréo)
    var p0L: Float = 0; var p1L: Float = 0; var p2L: Float = 0; var p3L: Float = 0; var p4L: Float = 0; var p5L: Float = 0; var p6L: Float = 0
    var p0R: Float = 0; var p1R: Float = 0; var p2R: Float = 0; var p3R: Float = 0; var p4R: Float = 0; var p5R: Float = 0; var p6R: Float = 0

    // Intégrateurs bruit brun
    var brownL: Float = 0
    var brownR: Float = 0

    // Chaînes Biquad 24 dB/oct par mode (suppriment totalement l'effet grésillement / aigus agressifs)
    var hpL = BiquadFilter(); var hpR = BiquadFilter()
    var lp1L = BiquadFilter(); var lp1R = BiquadFilter()
    var lp2L = BiquadFilter(); var lp2R = BiquadFilter()

    // Filtres dédiés à la houle grave de l'océan et à la nappe pluie
    var oceanDeepL = BiquadFilter(); var oceanDeepR = BiquadFilter()
    var oceanWashL = BiquadFilter(); var oceanWashR = BiquadFilter()

    // Gouttes d'eau douces (4 voix polyphoniques) + compteur d'espacement naturel
    var drop0 = WaterDropVoice()
    var drop1 = WaterDropVoice()
    var drop2 = WaterDropVoice()
    var drop3 = WaterDropVoice()
    var samplesUntilNextDrop: Int = 14000

    // Phases LFO lentes (vagues océan & respiration douce de la pluie)
    var wavePhase1: Double = 0.0
    var wavePhase2: Double = 2.1
    var stereoPhase: Double = 0.4
    var rainBreathPhase: Double = 0.0
    var filterUpdateCounter: Int = 0

    // Paramètres lissés
    var currentGain: Float = 0
    var targetGain: Float = 0
    var requestedMode: Int32 = 0
    var appliedMode: Int32 = -1
    var sampleRate: Double = 44100.0

    func configureFilters(for mode: Int32, sampleRate sr: Double) {
        self.sampleRate = sr
        self.appliedMode = mode

        hpL.reset(); hpR.reset()
        lp1L.reset(); lp1R.reset()
        lp2L.reset(); lp2R.reset()
        oceanDeepL.reset(); oceanDeepR.reset()
        oceanWashL.reset(); oceanWashR.reset()

        switch mode {
        case 1: // Bruit brun très chaud et profond (façon « Bruit sombre » Apple, zéro souffle aigu)
            hpL.setHighPass(cutoff: 38.0, q: 0.7071, sampleRate: sr)
            hpR.setHighPass(cutoff: 38.0, q: 0.7071, sampleRate: sr)
            lp1L.setLowPass(cutoff: 290.0, q: 0.7071, sampleRate: sr)
            lp1R.setLowPass(cutoff: 290.0, q: 0.7071, sampleRate: sr)
            lp2L.setLowPass(cutoff: 480.0, q: 0.7071, sampleRate: sr)
            lp2R.setLowPass(cutoff: 480.0, q: 0.7071, sampleRate: sr)

        case 2: // Bruit rose velouté (aigus adoucis au-delà de 1,1 kHz pour un confort longue durée)
            hpL.setHighPass(cutoff: 55.0, q: 0.7071, sampleRate: sr)
            hpR.setHighPass(cutoff: 55.0, q: 0.7071, sampleRate: sr)
            lp1L.setLowPass(cutoff: 1050.0, q: 0.7071, sampleRate: sr)
            lp1R.setLowPass(cutoff: 1050.0, q: 0.7071, sampleRate: sr)
            lp2L.setLowPass(cutoff: 1650.0, q: 0.7071, sampleRate: sr)
            lp2R.setLowPass(cutoff: 1650.0, q: 0.7071, sampleRate: sr)

        case 3: // Océan : houle basse fixe + écume à coupure modulée dynamiquement
            hpL.setHighPass(cutoff: 42.0, q: 0.7071, sampleRate: sr)
            hpR.setHighPass(cutoff: 42.0, q: 0.7071, sampleRate: sr)
            oceanDeepL.setLowPass(cutoff: 220.0, q: 0.7071, sampleRate: sr)
            oceanDeepR.setLowPass(cutoff: 220.0, q: 0.7071, sampleRate: sr)
            oceanWashL.setLowPass(cutoff: 360.0, q: 0.65, sampleRate: sr)
            oceanWashR.setLowPass(cutoff: 360.0, q: 0.65, sampleRate: sr)
            lp2L.setLowPass(cutoff: 1350.0, q: 0.7071, sampleRate: sr)
            lp2R.setLowPass(cutoff: 1350.0, q: 0.7071, sampleRate: sr)

        default: // 0 : Pluie douce (nappe chaude filtrée 24 dB/oct + rares gouttelettes sinusoïdales)
            hpL.setHighPass(cutoff: 130.0, q: 0.7071, sampleRate: sr)
            hpR.setHighPass(cutoff: 130.0, q: 0.7071, sampleRate: sr)
            lp1L.setLowPass(cutoff: 1350.0, q: 0.65, sampleRate: sr)
            lp1R.setLowPass(cutoff: 1350.0, q: 0.65, sampleRate: sr)
            lp2L.setLowPass(cutoff: 2100.0, q: 0.7071, sampleRate: sr)
            lp2R.setLowPass(cutoff: 2100.0, q: 0.7071, sampleRate: sr)
            oceanDeepL.setLowPass(cutoff: 260.0, q: 0.7071, sampleRate: sr)
            oceanDeepR.setLowPass(cutoff: 260.0, q: 0.7071, sampleRate: sr)
        }
    }

    @inline(__always)
    func nextUnitRandom(_ state: inout UInt64) -> Float {
        var x = state
        x ^= x >> 12
        x ^= x << 25
        x ^= x >> 27
        state = x
        let mixed = x &* 0x2545F4914F6CDD1D
        return Float(mixed >> 40) * (1.0 / 16777216.0)
    }

    @inline(__always)
    func nextWhite(left: Bool) -> Float {
        let u = left ? nextUnitRandom(&rngL) : nextUnitRandom(&rngR)
        return (u * 2.0) - 1.0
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
    private func spawnGentleRaindrop() {
        let uPitch = Double(nextUnitRandom(&rngDrop))
        let uAmp = nextUnitRandom(&rngDrop)
        let uPan = nextUnitRandom(&rngDrop)
        let freq = 620.0 + uPitch * 980.0
        let amp: Float = 0.016 + uAmp * 0.022

        if !drop0.active {
            drop0.trigger(freq: freq, amplitude: amp, pan: uPan, sampleRate: sampleRate)
        } else if !drop1.active {
            drop1.trigger(freq: freq, amplitude: amp, pan: uPan, sampleRate: sampleRate)
        } else if !drop2.active {
            drop2.trigger(freq: freq, amplitude: amp, pan: uPan, sampleRate: sampleRate)
        } else if !drop3.active {
            drop3.trigger(freq: freq, amplitude: amp, pan: uPan, sampleRate: sampleRate)
        }
    }

    @inline(__always)
    func renderSample() -> (Float, Float) {
        let desired = requestedMode
        if appliedMode != desired {
            configureFilters(for: desired, sampleRate: sampleRate)
            // Petit fondu rapide pour éviter tout clic au changement de mode
            currentGain *= 0.25
        }

        // Lissage du gain (~140 ms) pour un démarrage / arrêt sans aucun clic
        let coeff: Float = 0.00055
        currentGain += (targetGain - currentGain) * coeff

        if currentGain < 0.00005 && targetGain == 0 {
            currentGain = 0
            return (0, 0)
        }

        let wL = nextWhite(left: true)
        let wR = nextWhite(left: false)
        // Léger mélange stéréo doux en amont (évite l'effet « sable dans chaque oreille » au casque)
        let softL = wL * 0.84 + wR * 0.16
        let softR = wR * 0.84 + wL * 0.16

        var outL: Float = 0
        var outR: Float = 0

        switch appliedMode {
        case 1: // Bruit brun profond et velouté (24 dB/oct)
            brownL = (brownL + 0.020 * softL) / 1.020
            brownR = (brownR + 0.020 * softR) / 1.020
            let fL = lp2L.process(lp1L.process(hpL.process(brownL)))
            let fR = lp2R.process(lp1R.process(hpR.process(brownR)))
            outL = fL * 3.4
            outR = fR * 3.4

        case 2: // Bruit rose soyeux et reposant (sans aigus stridents)
            let pkL = nextPink(white: softL, left: true)
            let pkR = nextPink(white: softR, left: false)
            let fL = lp2L.process(lp1L.process(hpL.process(pkL)))
            let fR = lp2R.process(lp1R.process(hpR.process(pkR)))
            outL = fL * 1.15
            outR = fR * 1.15

        case 3: // Océan : vagues asymétriques avec balayage réel de la fréquence de coupure
            let dt = 1.0 / max(8000.0, sampleRate)
            wavePhase1 += dt * 0.105 * 2.0 * .pi // ~9.5 s par vague principale
            wavePhase2 += dt * 0.063 * 2.0 * .pi // ~15.8 s variation naturelle
            stereoPhase += dt * 0.037 * 2.0 * .pi
            if wavePhase1 > 2.0 * .pi { wavePhase1 -= 2.0 * .pi }
            if wavePhase2 > 2.0 * .pi { wavePhase2 -= 2.0 * .pi }
            if stereoPhase > 2.0 * .pi { stereoPhase -= 2.0 * .pi }

            // Enveloppe asymétrique réaliste (creux calme puis crête qui déferle doucement)
            let w1 = 0.5 - 0.5 * cos(wavePhase1)
            let w2 = 0.5 - 0.5 * cos(wavePhase2)
            let crest = pow(0.72 * w1 + 0.28 * w2, 1.75)

            // Met à jour la fréquence du filtre de l'écume toutes les 64 samples (0 artefact)
            filterUpdateCounter += 1
            if filterUpdateCounter >= 64 {
                filterUpdateCounter = 0
                let panMod = 0.08 * sin(stereoPhase)
                let cutL = 170.0 + (crest + panMod) * 760.0
                let cutR = 170.0 + (crest - panMod) * 760.0
                oceanWashL.setLowPass(cutoff: cutL, q: 0.62, sampleRate: sampleRate)
                oceanWashR.setLowPass(cutoff: cutR, q: 0.62, sampleRate: sampleRate)
            }

            let pkL = nextPink(white: softL, left: true)
            let pkR = nextPink(white: softR, left: false)
            let cleanL = hpL.process(pkL)
            let cleanR = hpR.process(pkR)

            let deepL = oceanDeepL.process(cleanL)
            let deepR = oceanDeepR.process(cleanR)
            let washL = lp2L.process(oceanWashL.process(cleanL))
            let washR = lp2R.process(oceanWashR.process(cleanR))

            let washEnv = Float(0.22 + 0.78 * crest)
            let deepEnv = Float(0.55 + 0.45 * w1)
            outL = (deepL * 1.45 * deepEnv) + (washL * 1.05 * washEnv)
            outR = (deepR * 1.45 * deepEnv) + (washR * 1.05 * washEnv)

        default: // 0 : Pluie douce (nappe chaude filtrée 24 dB/oct + micro-gouttes résonantes naturelles)
            let dt = 1.0 / max(8000.0, sampleRate)
            rainBreathPhase += dt * 0.08 * 2.0 * .pi
            if rainBreathPhase > 2.0 * .pi { rainBreathPhase -= 2.0 * .pi }
            let breath = Float(0.92 + 0.08 * sin(rainBreathPhase))

            let pkL = nextPink(white: softL, left: true)
            let pkR = nextPink(white: softR, left: false)

            // Nappe de pluie adoucie (130 Hz → 1350 Hz) + léger tapis grave lointain
            let rainL = lp2L.process(lp1L.process(hpL.process(pkL)))
            let rainR = lp2R.process(lp1R.process(hpR.process(pkR)))
            let bedL = oceanDeepL.process(pkL)
            let bedR = oceanDeepR.process(pkR)

            // Gouttelettes espacées naturellement (~2 à 5 par seconde, sans aucun grésillement)
            samplesUntilNextDrop -= 1
            if samplesUntilNextDrop <= 0 {
                spawnGentleRaindrop()
                let uWait = Double(nextUnitRandom(&rngDrop))
                // Intervalle aléatoire entre 180 ms et 520 ms
                samplesUntilNextDrop = Int((0.18 + uWait * 0.34) * sampleRate)
            }

            let d0 = drop0.render(sampleRate: sampleRate)
            let d1 = drop1.render(sampleRate: sampleRate)
            let d2 = drop2.render(sampleRate: sampleRate)
            let d3 = drop3.render(sampleRate: sampleRate)
            let dropsL = d0.0 + d1.0 + d2.0 + d3.0
            let dropsR = d0.1 + d1.1 + d2.1 + d3.1

            outL = (rainL * 0.92 * breath) + (bedL * 0.55) + dropsL
            outR = (rainR * 0.92 * breath) + (bedR * 0.55) + dropsR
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
                dspState.targetGain = Float(clamped * clamped * 0.62)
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
        dspState.requestedMode = sound.modeCode
        let gain = Float(volume * volume * 0.62)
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

        // Laisse 220 ms au fondu de sortie pour éviter tout clic audio avant de couper le moteur
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isPlaying else { return }
            self.teardownEngine()
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: work)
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
        dspState.configureFilters(for: activeSound.modeCode, sampleRate: sr)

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
