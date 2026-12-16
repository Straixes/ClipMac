import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Mini-schéma géométrique d'écran dessiné au trait pour chaque position de fenêtre
struct SnapZonePreview: View {
    let position: SnapPosition

    var body: some View {
        Canvas { context, size in
            let outer = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
            let screenPath = Path(roundedRect: outer, cornerRadius: 2.6)
            context.stroke(screenPath, with: .color(.primary.opacity(0.38)), lineWidth: 1.0)

            if position == .restore {
                let inner = outer.insetBy(dx: 3.5, dy: 2.5)
                let p = Path(roundedRect: inner, cornerRadius: 1.5)
                context.stroke(p, with: .color(.primary.opacity(0.65)), style: StrokeStyle(lineWidth: 1.0, dash: [2, 1.5]))
                return
            }

            let pad: CGFloat = 2.0
            let box = outer.insetBy(dx: pad, dy: pad)
            let zone: CGRect

            switch position {
            case .leftHalf:
                zone = CGRect(x: box.minX, y: box.minY, width: box.width * 0.48, height: box.height)
            case .rightHalf:
                zone = CGRect(x: box.maxX - box.width * 0.48, y: box.minY, width: box.width * 0.48, height: box.height)
            case .topHalf:
                zone = CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.48)
            case .bottomHalf:
                zone = CGRect(x: box.minX, y: box.maxY - box.height * 0.48, width: box.width, height: box.height * 0.48)
            case .maximize:
                zone = box
            case .center:
                zone = box.insetBy(dx: box.width * 0.17, dy: box.height * 0.14)
            case .topLeft:
                zone = CGRect(x: box.minX, y: box.minY, width: box.width * 0.48, height: box.height * 0.48)
            case .topRight:
                zone = CGRect(x: box.maxX - box.width * 0.48, y: box.minY, width: box.width * 0.48, height: box.height * 0.48)
            case .bottomLeft:
                zone = CGRect(x: box.minX, y: box.maxY - box.height * 0.48, width: box.width * 0.48, height: box.height * 0.48)
            case .bottomRight:
                zone = CGRect(x: box.maxX - box.width * 0.48, y: box.maxY - box.height * 0.48, width: box.width * 0.48, height: box.height * 0.48)
            case .leftThird:
                zone = CGRect(x: box.minX, y: box.minY, width: box.width * 0.32, height: box.height)
            case .centerThird:
                zone = CGRect(x: box.midX - box.width * 0.16, y: box.minY, width: box.width * 0.32, height: box.height)
            case .rightThird:
                zone = CGRect(x: box.maxX - box.width * 0.32, y: box.minY, width: box.width * 0.32, height: box.height)
            case .restore:
                zone = box
            }

            let fillPath = Path(roundedRect: zone, cornerRadius: 1.4)
            context.fill(fillPath, with: .color(.primary.opacity(0.72)))
        }
        .frame(width: 21, height: 14)
    }
}

struct HubPanelView: View {
    @ObservedObject var suite: SuiteSettingsStore
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var sysMon: SystemMonitorManager
    @ObservedObject var keepAwake: KeepAwakeManager
    @ObservedObject var winSnap: WindowSnapManager
    @ObservedObject var finderCut: FinderCutManager
    @ObservedObject var screenCapture: ScreenCaptureManager
    @ObservedObject var ambient: AmbientSoundManager
    @ObservedObject var speedTest: SpeedTestManager
    @ObservedObject var imgConv: ImageConverterManager

    let onOpenClipboard: () -> Void
    let onSnapWindow: (SnapPosition) -> Void
    let onLayoutChanged: () -> Void

    private let warmAmber = Color(nsColor: NSColor(calibratedRed: 0.94, green: 0.54, blue: 0.20, alpha: 1.0))

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow)

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 13)
                    .padding(.top, 11)
                    .padding(.bottom, 9)

                hairline

                if suite.showModuleSettings {
                    preferencesBody
                } else {
                    modulesBody
                }
            }
        }
        .frame(width: 356)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.8)
        )
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.8)
    }

    // MARK: - Barre supérieure sobre

    private var topBar: some View {
        HStack(spacing: 6) {
            Text("ClipMac")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            if suite.clipboardEnabled {
                Button(action: onOpenClipboard) {
                    HStack(spacing: 5) {
                        Text("Presse-papiers")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.88))
                        Text(compactShortcut(clipboard.shortcutPreset.label))
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }

            Button {
                suite.isHubPinned.toggle()
            } label: {
                Image(systemName: suite.isHubPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(suite.isHubPinned ? warmAmber : .secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(suite.isHubPinned ? warmAmber.opacity(0.14) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help(suite.isHubPinned ? "Désépingler le panneau" : "Garder le panneau ouvert (pratique pour glisser plusieurs fichiers)")

            Button {
                suite.showModuleSettings.toggle()
                onLayoutChanged()
            } label: {
                Image(systemName: suite.showModuleSettings ? "checkmark" : "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(suite.showModuleSettings ? .primary : .secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(suite.showModuleSettings ? Color.primary.opacity(0.09) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help("Réglages et modules")
        }
    }

    // MARK: - Corps principal (sections séparées par de fins filets, sans boîtes imbriquées)

    private var modulesBody: some View {
        let enabledSections = [
            suite.systemMonitorEnabled,
            suite.speedTestEnabled,
            suite.keepAwakeEnabled,
            suite.ambientSoundEnabled,
            suite.windowSnapEnabled,
            suite.imageConverterEnabled
        ].filter { $0 }.count

        let vPad: CGFloat = enabledSections >= 6 ? 9 : 11

        return VStack(spacing: 0) {
            if enabledSections == 0 {
                VStack(spacing: 8) {
                    Text("Aucun module affiché")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("Choisir les outils…") {
                        suite.showModuleSettings = true
                        onLayoutChanged()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 28)
            } else {
                if suite.systemMonitorEnabled {
                    systemSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                    if suite.speedTestEnabled || suite.keepAwakeEnabled || suite.ambientSoundEnabled || suite.windowSnapEnabled || suite.imageConverterEnabled {
                        hairline.padding(.horizontal, 13)
                    }
                }

                if suite.speedTestEnabled {
                    speedTestSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                    if suite.keepAwakeEnabled || suite.ambientSoundEnabled || suite.windowSnapEnabled || suite.imageConverterEnabled {
                        hairline.padding(.horizontal, 13)
                    }
                }

                if suite.keepAwakeEnabled {
                    keepAwakeSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                    if suite.ambientSoundEnabled || suite.windowSnapEnabled || suite.imageConverterEnabled {
                        hairline.padding(.horizontal, 13)
                    }
                }

                if suite.ambientSoundEnabled {
                    ambientSoundSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                    if suite.windowSnapEnabled || suite.imageConverterEnabled {
                        hairline.padding(.horizontal, 13)
                    }
                }

                if suite.windowSnapEnabled {
                    windowSnapSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                    if suite.imageConverterEnabled {
                        hairline.padding(.horizontal, 13)
                    }
                }

                if suite.imageConverterEnabled {
                    imageConverterSection
                        .padding(.horizontal, 13)
                        .padding(.vertical, vPad)
                }
            }
        }
    }

    // MARK: - 1. Système (monochrome calme, chiffres tabulaires)

    private var systemSection: some View {
        let snap = sysMon.snapshot
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionLabel("SYSTÈME")
                Spacer()

                if let batt = snap.batteryPercent {
                    HStack(spacing: 3) {
                        Image(systemName: snap.isCharging ? "bolt.fill" : "battery.75percent")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                        Text("\(batt)%")
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Text("↓ \(SystemMonitorManager.formatRate(snap.downloadBytesPerSec))  ↑ \(SystemMonitorManager.formatRate(snap.uploadBytesPerSec))")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 10) {
                quietMetricColumn(
                    label: "CPU",
                    value: String(format: "%.0f%%", snap.cpuPercent),
                    detail: "Charge",
                    percent: snap.cpuPercent
                )
                quietMetricColumn(
                    label: "Mémoire",
                    value: SystemMonitorManager.formatGigabytes(snap.memoryUsedBytes),
                    detail: "sur \(SystemMonitorManager.formatGigabytes(snap.memoryTotalBytes))",
                    percent: snap.memoryPercent
                )
                quietMetricColumn(
                    label: "Disque",
                    value: SystemMonitorManager.formatGigabytes(snap.diskTotalBytes > snap.diskUsedBytes ? snap.diskTotalBytes - snap.diskUsedBytes : 0),
                    detail: "libres",
                    percent: snap.diskPercent
                )
            }
        }
    }

    private func quietMetricColumn(label: String, value: String, detail: String, percent: Double) -> some View {
        let clamped = min(100, max(0, percent))
        let isHigh = clamped >= 86
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(value)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(isHigh ? warmAmber : Color.primary.opacity(0.58))
                        .frame(width: max(2.5, geo.size.width * CGFloat(clamped / 100.0)))
                }
            }
            .frame(height: 3.5)

            Text(detail)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 1b. Test de débit internet (Apple networkQuality natif)

    private var speedTestSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                sectionLabel("DÉBIT INTERNET")

                if let msg = speedTest.statusFeedback {
                    Text(msg)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let res = speedTest.lastResult, !speedTest.isRunning {
                    Text(ClipboardItem.relativeTime(from: res.testedAt))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Menu {
                    Toggle("Mode rapide (~8 s)", isOn: $speedTest.fastMode)
                    Toggle("Test séquentiel (débit crête)", isOn: $speedTest.sequentialMode)
                    if speedTest.lastResult != nil {
                        Divider()
                        Button("Copier le dernier résultat") {
                            speedTest.copyLastResult()
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(speedTest.fastMode ? "Rapide" : "Complet")
                            .font(.system(size: 10))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 8) {
                if speedTest.isRunning {
                    ProgressView()
                        .controlSize(.small)
                    Text("Mesure en cours… \(speedTest.elapsedSeconds)s")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("Annuler") {
                        speedTest.cancel()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else if let res = speedTest.lastResult {
                    HStack(spacing: 10) {
                        HStack(spacing: 3) {
                            Text("↓")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(res.formattedDownload)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                        HStack(spacing: 3) {
                            Text("↑")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(res.formattedUpload)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                        if res.pingMs != nil {
                            Text(res.formattedPing)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)

                    Spacer(minLength: 4)

                    Button {
                        speedTest.copyLastResult()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copier le résultat (\(res.copyableSummary))")

                    Button("Tester") {
                        speedTest.startTest()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("Tester la vitesse réseau")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button("Tester") {
                        speedTest.startTest()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )

            if let err = speedTest.errorMessage {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 2. Anti-veille (barre segmentée façon Control Center)

    private var keepAwakeSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("ANTI-VEILLE")

                if keepAwake.isActive {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(warmAmber)
                            .frame(width: 5.5, height: 5.5)
                        Text(keepAwake.formattedRemaining)
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                    .padding(.leading, 4)
                }

                Spacer()

                Button {
                    keepAwake.keepDisplayAwake.toggle()
                } label: {
                    Text(keepAwake.keepDisplayAwake ? "Écran maintenu" : "Système seul")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Cliquer pour basculer : garder l'écran allumé ou empêcher uniquement la mise en veille du Mac")
            }

            // Piste segmentée unifiée
            HStack(spacing: 2) {
                segmentedOption(
                    label: "Off",
                    isSelected: !keepAwake.isActive,
                    highlightAmber: false
                ) {
                    keepAwake.deactivate()
                }

                ForEach(KeepAwakeDuration.allCases) { dur in
                    let active = keepAwake.isActive && keepAwake.activeDuration == dur
                    segmentedOption(
                        label: dur.shortLabel,
                        isSelected: active,
                        highlightAmber: true
                    ) {
                        if active {
                            keepAwake.deactivate()
                        } else {
                            keepAwake.activate(duration: dur)
                        }
                    }
                }
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
        }
    }

    private func segmentedOption(label: String, isSelected: Bool, highlightAmber: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(
                    isSelected
                        ? (highlightAmber ? Color.white : Color.primary)
                        : Color.secondary
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isSelected
                                ? (highlightAmber ? warmAmber : Color.primary.opacity(0.11))
                                : Color.clear
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2b. Bruit de fond anti-distraction (100 % hors-ligne AVAudioEngine)

    private var ambientSoundSection: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                sectionLabel("BRUIT DE FOND")

                if ambient.isPlaying {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(warmAmber)
                            .frame(width: 5.5, height: 5.5)
                        Text(ambient.formattedRemaining ?? ambient.activeSound.fullLabel)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .padding(.leading, 2)
                }

                Spacer()

                Menu {
                    ForEach(AmbientTimerDuration.allCases) { dur in
                        Button {
                            ambient.autoStopDuration = dur
                        } label: {
                            Text(ambient.autoStopDuration == dur ? "✓ Arrêt : \(dur.label)" : "   Arrêt : \(dur.label)")
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(ambient.autoStopDuration == .none ? "Continu" : ambient.autoStopDuration.label)
                            .font(.system(size: 10))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 2) {
                segmentedOption(
                    label: "Off",
                    isSelected: !ambient.isPlaying,
                    highlightAmber: false
                ) {
                    ambient.stop()
                }

                ForEach(AmbientSoundType.allCases) { sound in
                    let active = ambient.isPlaying && ambient.activeSound == sound
                    segmentedOption(
                        label: sound.shortLabel,
                        isSelected: active,
                        highlightAmber: true
                    ) {
                        ambient.toggle(sound)
                    }
                }
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )

            if ambient.isPlaying {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.1")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Slider(value: $ambient.volume, in: 0.05...1.0)
                        .controlSize(.mini)
                    Text("\(Int(round(ambient.volume * 100)))%")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                }
            }
        }
    }

    // MARK: - 3. Fenêtres (schémas géométriques sur mesure)

    private var windowSnapSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("FENÊTRES")

                if let msg = winSnap.statusFeedback {
                    Text(msg)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Menu {
                    Toggle("Raccourcis globaux (⌃⌥)", isOn: $winSnap.shortcutsEnabled)
                    Divider()
                    ForEach([0, 6, 12], id: \.self) { gap in
                        Button {
                            winSnap.windowGap = gap
                        } label: {
                            Text(winSnap.windowGap == gap ? "✓ Marge \(gap) px" : "   Marge \(gap) px")
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(winSnap.windowGap == 0 ? "0 px" : "\(winSnap.windowGap) px")
                            .font(.system(size: 10).monospacedDigit())
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if !winSnap.isAccessibilityGranted {
                HStack(spacing: 8) {
                    Text("Accès Accessibilité requis")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Autoriser…") {
                        winSnap.requestAccessibilityPermission()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }

            // 4 actions principales avec mini-écran + raccourci discret
            HStack(spacing: 6) {
                primarySnapButton(.leftHalf, label: "Gauche")
                primarySnapButton(.rightHalf, label: "Droite")
                primarySnapButton(.maximize, label: "Plein")
                primarySnapButton(.center, label: "Centre")
            }

            // Rangée secondaire épurée (Haut/Bas, Quarts, Tiers, Restaurer)
            HStack(spacing: 4) {
                ForEach([
                    SnapPosition.topHalf,
                    .bottomHalf,
                    .topLeft,
                    .topRight,
                    .bottomLeft,
                    .bottomRight,
                    .leftThird,
                    .rightThird,
                    .restore
                ]) { pos in
                    Button {
                        onSnapWindow(pos)
                    } label: {
                        SnapZonePreview(position: pos)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(pos.shortcutBadge.map { "\(pos.title) (\($0))" } ?? pos.title)
                }
            }
        }
    }

    private func primarySnapButton(_ pos: SnapPosition, label: String) -> some View {
        Button {
            onSnapWindow(pos)
        } label: {
            VStack(spacing: 4) {
                SnapZonePreview(position: pos)
                HStack(spacing: 3) {
                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.9))
                    if let sc = pos.shortcutBadge {
                        Text(sc)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(pos.shortcutBadge.map { "\(pos.title) (\($0))" } ?? pos.title)
    }

    // MARK: - 4. Images (compact, glisser-déposer + barre d'options sobre)

    private var imageConverterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                sectionLabel("IMAGES")
                Spacer()

                Menu {
                    ForEach(ImageResizeOption.allCases) { opt in
                        Button {
                            imgConv.resizeOption = opt
                        } label: {
                            Text(imgConv.resizeOption == opt ? "✓ \(opt.label)" : "   \(opt.label)")
                        }
                    }
                    Divider()
                    Toggle("Retirer GPS & EXIF", isOn: $imgConv.stripMetadata)
                } label: {
                    HStack(spacing: 3) {
                        Text("\(shortResizeLabel(imgConv.resizeOption))\(imgConv.stripMetadata ? " · Sans EXIF" : "")")
                            .font(.system(size: 10))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Sélecteur de format segmenté sobre
            HStack(spacing: 2) {
                ForEach(imgConv.availableFormats) { fmt in
                    segmentedOption(
                        label: fmt.label,
                        isSelected: imgConv.outputFormat == fmt,
                        highlightAmber: false
                    ) {
                        imgConv.outputFormat = fmt
                    }
                }
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )

            if imgConv.outputFormat.supportsQualitySlider {
                HStack(spacing: 8) {
                    Text("Qualité")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $imgConv.quality, in: 0.30...1.0, step: 0.02)
                        .controlSize(.mini)
                    Text("\(Int(round(imgConv.quality * 100)))%")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .trailing)
                }
            }

            // Zone de dépôt sobre (fonctionne aussi en glissant sur l'icône de la barre de menus)
            HStack(spacing: 8) {
                if imgConv.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                    Text("Conversion…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(imgConv.isDropTargeted ? .primary : .tertiary)

                    Text(imgConv.isDropTargeted ? "Relâcher pour convertir" : "Déposer ici ou sur l'icône")
                        .font(.system(size: 11))
                        .foregroundStyle(imgConv.isDropTargeted ? .primary : .secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button("Choisir…") {
                        imgConv.pickAndConvertFiles()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        imgConv.convertFromClipboard()
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Convertir l'image actuellement dans le presse-papiers")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(imgConv.isDropTargeted ? 0.09 : 0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(imgConv.isDropTargeted ? 0.35 : 0.10),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $imgConv.isDropTargeted) { providers in
                handleImageDrop(providers: providers)
            }

            if let err = imgConv.errorMessage {
                Text(err)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            if let res = imgConv.lastResult {
                HStack(spacing: 6) {
                    Text(res.summaryTitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(res.savingsBadge)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Button("Finder") {
                        imgConv.revealLastResultInFinder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))

                    Text("·")
                        .foregroundStyle(.tertiary)

                    Button("Copier") {
                        imgConv.copyLastResultToClipboard()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            }
        }
    }

    private func handleImageDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var droppedURLs: [URL] = []

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var foundURL: URL?
                if let data = item as? Data {
                    foundURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    foundURL = url
                } else if let nsurl = item as? NSURL {
                    foundURL = nsurl as URL
                }
                if let u = foundURL {
                    lock.lock()
                    droppedURLs.append(u)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !droppedURLs.isEmpty {
                imgConv.processURLs(droppedURLs)
            }
        }
        return true
    }

    // MARK: - Panneau de réglages épuré

    private var preferencesBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("MODULES")

            VStack(spacing: 0) {
                prefToggleRow("Presse-papiers (\(compactShortcut(clipboard.shortcutPreset.label)))", isOn: Binding(
                    get: { suite.clipboardEnabled },
                    set: { suite.clipboardEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Moniteur système", isOn: Binding(
                    get: { suite.systemMonitorEnabled },
                    set: { suite.systemMonitorEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Test de débit internet", isOn: Binding(
                    get: { suite.speedTestEnabled },
                    set: { suite.speedTestEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Anti-veille (Keep Awake)", isOn: Binding(
                    get: { suite.keepAwakeEnabled },
                    set: { suite.keepAwakeEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Bruit de fond (Pluie / Brun / Océan)", isOn: Binding(
                    get: { suite.ambientSoundEnabled },
                    set: { suite.ambientSoundEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Placement de fenêtres", isOn: Binding(
                    get: { suite.windowSnapEnabled },
                    set: { suite.windowSnapEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Couper-coller Finder (⌘X / ⌘V)", isOn: Binding(
                    get: { suite.finderCutEnabled },
                    set: { suite.finderCutEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Supprimer Finder (⌫ → Corbeille)", isOn: Binding(
                    get: { suite.finderDeleteToTrashEnabled },
                    set: { suite.finderDeleteToTrashEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Capture de zone (\(screenCapture.shortcutPreset.compactLabel))", isOn: Binding(
                    get: { suite.screenCaptureEnabled },
                    set: { suite.screenCaptureEnabled = $0; onLayoutChanged() }
                ))
                hairline
                prefToggleRow("Convertisseur d'images", isOn: Binding(
                    get: { suite.imageConverterEnabled },
                    set: { suite.imageConverterEnabled = $0; onLayoutChanged() }
                ))
            }
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            sectionLabel("GÉNÉRAL")
                .padding(.top, 2)

            VStack(spacing: 0) {
                prefToggleRow("Afficher CPU · RAM dans la barre", isOn: $sysMon.showInMenuBar)
                hairline
                prefToggleRow("Ouvrir au démarrage du Mac", isOn: Binding(
                    get: { clipboard.launchAtLogin },
                    set: { newVal in
                        LaunchAgentManager.shared.setEnabled(newVal)
                        clipboard.launchAtLogin = LaunchAgentManager.shared.isEnabled
                    }
                ))
            }
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            HStack {
                Button("Terminé") {
                    suite.showModuleSettings = false
                    onLayoutChanged()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Quitter ClipMac") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
        .padding(13)
    }

    private func prefToggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .padding(.vertical, 6.5)
    }

    // MARK: - Petits utilitaires de style

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.tertiary)
    }

    private func compactShortcut(_ label: String) -> String {
        label.replacingOccurrences(of: " + ", with: "")
    }

    private func shortResizeLabel(_ opt: ImageResizeOption) -> String {
        switch opt {
        case .original: return "Origine"
        case .max2560: return "2560 px"
        case .max1920: return "1920 px"
        case .max1280: return "1280 px"
        case .half: return "50 %"
        }
    }
}
