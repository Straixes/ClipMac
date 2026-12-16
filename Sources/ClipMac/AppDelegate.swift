import AppKit

/// Dessine l'icône géométrique sur mesure de la barre de menus (18×18 pt, traits 1.45 pt, monochrome Apple)
enum MenuBarIconFactory {
    static func makeIcon(keepAwakeActive: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            let lw: CGFloat = 1.45

            // Carte verticale gauche
            let leftRect = NSRect(x: 2.3, y: 3.1, width: 6.4, height: 11.8)
            let leftPath = NSBezierPath(roundedRect: leftRect, xRadius: 2.0, yRadius: 2.0)
            leftPath.lineWidth = lw
            leftPath.stroke()

            // Module haut-droite : plein si Keep Awake est actif, contour sinon
            let topRight = NSRect(x: 10.8, y: 9.8, width: 4.9, height: 5.1)
            if keepAwakeActive {
                let filledRect = topRight.insetBy(dx: -0.45, dy: -0.45)
                let filledPath = NSBezierPath(roundedRect: filledRect, xRadius: 1.8, yRadius: 1.8)
                filledPath.fill()
            } else {
                let topPath = NSBezierPath(roundedRect: topRight, xRadius: 1.6, yRadius: 1.6)
                topPath.lineWidth = lw
                topPath.stroke()
            }

            // Module bas-droite
            let botRight = NSRect(x: 10.8, y: 3.1, width: 4.9, height: 4.5)
            let botPath = NSBezierPath(roundedRect: botRight, xRadius: 1.6, yRadius: 1.6)
            botPath.lineWidth = lw
            botPath.stroke()

            return true
        }
        img.isTemplate = true
        return img
    }
}

/// Permet de glisser une image depuis le Finder directement sur l'icône de la barre de menus
final class StatusItemDropOverlayView: NSView {
    var onHoverWithFiles: (() -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private var hoverTimer: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Laisse passer tous les clics normaux au NSStatusBarButton en dessous
    override func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !extractImageURLs(from: sender).isEmpty else { return [] }

        hoverTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onHoverWithFiles?()
        }
        hoverTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hoverTimer?.cancel()
        hoverTimer = nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hoverTimer?.cancel()
        hoverTimer = nil
        let urls = extractImageURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }

    private func extractImageURLs(from info: NSDraggingInfo) -> [URL] {
        let pb = info.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else {
            return []
        }
        return urls.filter { ImageConverterManager.isSupportedImageFile($0) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupStatusBarItem()
        setupHotKeysAndModules()
        setupDistributedListener()

        ClipboardStore.shared.startMonitoring()
        PanelController.shared.setupIfNeeded()
        HubPanelController.shared.setupIfNeeded()
        SuiteSettingsStore.shared.applyAllModuleStatesOnLaunch()
        updateStatusBarAppearance()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if KeepAwakeManager.shared.isActive {
            KeepAwakeManager.shared.deactivate()
        }
        if ScreenCaptureManager.shared.isCapturing {
            ScreenCaptureManager.shared.cancelInteractiveCapture()
        }
        AmbientSoundManager.shared.stopImmediately()
        SpeedTestManager.shared.cancel()
        FinderCutManager.shared.stop()
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])

            let dropView = StatusItemDropOverlayView(frame: button.bounds)
            dropView.autoresizingMask = [.width, .height]
            dropView.onHoverWithFiles = { [weak button] in
                guard SuiteSettingsStore.shared.imageConverterEnabled else { return }
                if !HubPanelController.shared.isVisible {
                    HubPanelController.shared.showPanel(anchorStatusButton: button)
                }
            }
            dropView.onDropFiles = { [weak button] urls in
                guard SuiteSettingsStore.shared.imageConverterEnabled else { return }
                if !HubPanelController.shared.isVisible {
                    HubPanelController.shared.showPanel(anchorStatusButton: button)
                }
                ImageConverterManager.shared.processURLs(urls)
            }
            button.addSubview(dropView)
        }
        self.statusItem = item

        KeepAwakeManager.shared.onStateChanged = { [weak self] in
            DispatchQueue.main.async {
                self?.updateStatusBarAppearance()
            }
        }

        SystemMonitorManager.shared.onMenuBarDisplayChanged = { [weak self] in
            DispatchQueue.main.async {
                self?.updateStatusBarAppearance()
            }
        }
    }

    func updateStatusBarAppearance() {
        guard let button = statusItem?.button else { return }

        let keepAwake = KeepAwakeManager.shared
        button.image = MenuBarIconFactory.makeIcon(keepAwakeActive: keepAwake.isActive)

        if let metricsText = SystemMonitorManager.shared.menuBarCompactText {
            button.title = " \(metricsText)"
        } else {
            button.title = ""
        }

        let clipShortcut = ClipboardStore.shared.shortcutPreset.label
        let awakeInfo = keepAwake.isActive ? " • Anti-veille \(keepAwake.formattedRemaining)" : ""
        button.toolTip = "ClipMac — Clic : Hub • ⌥+Clic : Anti-veille • \(clipShortcut) : Presse-papiers\(awakeInfo)"
    }

    private func setupHotKeysAndModules() {
        HotKeyManager.shared.onHotKeyPressed = {
            guard SuiteSettingsStore.shared.clipboardEnabled else { return }
            PanelController.shared.togglePanel(anchorStatusButton: nil)
        }
    }

    private func setupDistributedListener() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.langq.clipmac.showPanel"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            HubPanelController.shared.showPanel(anchorStatusButton: self?.statusItem?.button)
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.langq.clipmac.requestAccessibility"),
            object: nil,
            queue: .main
        ) { _ in
            FinderCutManager.shared.requestAccessibilityPermission()
        }
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            HubPanelController.shared.togglePanel(anchorStatusButton: sender)
            return
        }

        if event.type == .rightMouseUp {
            showContextMenu(for: sender)
            return
        }

        if event.modifierFlags.contains(.option) && SuiteSettingsStore.shared.keepAwakeEnabled {
            KeepAwakeManager.shared.toggle()
            return
        }

        HubPanelController.shared.togglePanel(anchorStatusButton: sender)
    }

    private func showContextMenu(for button: NSStatusBarButton) {
        let menu = NSMenu()

        let hubItem = NSMenuItem(
            title: "Ouvrir le Hub",
            action: #selector(openHubFromMenu),
            keyEquivalent: ""
        )
        hubItem.target = self
        menu.addItem(hubItem)

        if SuiteSettingsStore.shared.clipboardEnabled {
            let clipItem = NSMenuItem(
                title: "Presse-papiers (\(ClipboardStore.shared.shortcutPreset.label))",
                action: #selector(openClipboardFromMenu),
                keyEquivalent: ""
            )
            clipItem.target = self
            menu.addItem(clipItem)
        }

        if SuiteSettingsStore.shared.screenCaptureEnabled {
            let capItem = NSMenuItem(
                title: "Capturer une zone (\(ScreenCaptureManager.shared.shortcutPreset.label))",
                action: #selector(captureAreaFromMenu),
                keyEquivalent: ""
            )
            capItem.target = self
            menu.addItem(capItem)
        }

        if SuiteSettingsStore.shared.keepAwakeEnabled {
            menu.addItem(.separator())
            let ka = KeepAwakeManager.shared
            if ka.isActive {
                let stopItem = NSMenuItem(
                    title: "Couper l'anti-veille (\(ka.formattedRemaining))",
                    action: #selector(stopKeepAwakeFromMenu),
                    keyEquivalent: ""
                )
                stopItem.target = self
                menu.addItem(stopItem)
            } else {
                let ka30 = NSMenuItem(title: "Anti-veille — 30 min", action: #selector(keepAwake30m), keyEquivalent: "")
                ka30.target = self
                menu.addItem(ka30)

                let ka1h = NSMenuItem(title: "Anti-veille — 1 heure", action: #selector(keepAwake1h), keyEquivalent: "")
                ka1h.target = self
                menu.addItem(ka1h)

                let kaInf = NSMenuItem(title: "Anti-veille — Indéfiniment", action: #selector(keepAwakeIndefinite), keyEquivalent: "")
                kaInf.target = self
                menu.addItem(kaInf)
            }
        }

        if SuiteSettingsStore.shared.ambientSoundEnabled {
            menu.addItem(.separator())
            let amb = AmbientSoundManager.shared
            if amb.isPlaying {
                let stopAmb = NSMenuItem(
                    title: "Couper le bruit de fond (\(amb.activeSound.shortLabel))",
                    action: #selector(stopAmbientFromMenu),
                    keyEquivalent: ""
                )
                stopAmb.target = self
                menu.addItem(stopAmb)
            } else {
                let rainItem = NSMenuItem(title: "Bruit de fond — Pluie douce", action: #selector(playAmbientRain), keyEquivalent: "")
                rainItem.target = self
                menu.addItem(rainItem)

                let brownItem = NSMenuItem(title: "Bruit de fond — Bruit brun", action: #selector(playAmbientBrown), keyEquivalent: "")
                brownItem.target = self
                menu.addItem(brownItem)
            }
        }

        menu.addItem(.separator())

        let clearItem = NSMenuItem(
            title: "Effacer l'historique non épinglé",
            action: #selector(clearHistoryFromMenu),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quitter ClipMac",
            action: #selector(quitFromMenu),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func openHubFromMenu() {
        HubPanelController.shared.showPanel(anchorStatusButton: statusItem?.button)
    }

    @objc private func openClipboardFromMenu() {
        PanelController.shared.showPanel(anchorStatusButton: statusItem?.button)
    }

    @objc private func captureAreaFromMenu() {
        ScreenCaptureManager.shared.startInteractiveCapture(mode: .image)
    }

    @objc private func stopKeepAwakeFromMenu() {
        KeepAwakeManager.shared.deactivate()
    }

    @objc private func keepAwake30m() {
        KeepAwakeManager.shared.activate(duration: .min30)
    }

    @objc private func keepAwake1h() {
        KeepAwakeManager.shared.activate(duration: .hour1)
    }

    @objc private func keepAwakeIndefinite() {
        KeepAwakeManager.shared.activate(duration: .indefinite)
    }

    @objc private func clearHistoryFromMenu() {
        ClipboardStore.shared.clearUnpinned()
    }

    @objc private func stopAmbientFromMenu() {
        AmbientSoundManager.shared.stop()
    }

    @objc private func playAmbientRain() {
        AmbientSoundManager.shared.play(.rain)
    }

    @objc private func playAmbientBrown() {
        AmbientSoundManager.shared.play(.brown)
    }

    @objc private func quitFromMenu() {
        NSApplication.shared.terminate(nil)
    }
}
