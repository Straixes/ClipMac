import AppKit
import SwiftUI
import Combine

final class HubPanelController {
    static let shared = HubPanelController()

    private var panel: ClipboardFloatingPanel?
    private var hostingView: NSHostingView<HubPanelView>?
    private(set) var previousApp: NSRunningApplication?
    private(set) var lastStatusButton: NSStatusBarButton?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private var layoutCancellables = Set<AnyCancellable>()

    let panelWidth: CGFloat = 356

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private init() {}

    func setupIfNeeded() {
        guard panel == nil else { return }

        let initialRect = NSRect(x: 0, y: 0, width: panelWidth, height: 460)
        let newPanel = ClipboardFloatingPanel(contentRect: initialRect)

        let rootView = HubPanelView(
            suite: SuiteSettingsStore.shared,
            clipboard: ClipboardStore.shared,
            sysMon: SystemMonitorManager.shared,
            keepAwake: KeepAwakeManager.shared,
            winSnap: WindowSnapManager.shared,
            finderCut: FinderCutManager.shared,
            screenCapture: ScreenCaptureManager.shared,
            ambient: AmbientSoundManager.shared,
            speedTest: SpeedTestManager.shared,
            imgConv: ImageConverterManager.shared,
            onOpenClipboard: { [weak self] in
                let btn = self?.lastStatusButton
                self?.hidePanel(restoreFocus: false)
                PanelController.shared.showPanel(anchorStatusButton: btn)
            },
            onSnapWindow: { [weak self] pos in
                // Garde la référence à la dernière app active hors ClipMac
                let front = NSWorkspace.shared.frontmostApplication
                if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
                    self?.previousApp = front
                }
                WindowSnapManager.shared.snap(pos, preferredApp: self?.previousApp)
            },
            onLayoutChanged: { [weak self] in
                DispatchQueue.main.async {
                    self?.resizeToFitContent()
                }
            }
        )

        let host = NSHostingView(rootView: rootView)
        host.frame = initialRect
        newPanel.contentView = host
        self.hostingView = host

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: newPanel,
            queue: .main
        ) { [weak self] _ in
            if ImageConverterManager.shared.isFilePickerOpen || SuiteSettingsStore.shared.isHubPinned {
                return
            }
            self?.hidePanel(restoreFocus: false)
        }

        // Recalcule la hauteur dès qu'un résultat ou état d'interface change
        ImageConverterManager.shared.$lastResult
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        ImageConverterManager.shared.$outputFormat
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        WindowSnapManager.shared.$isAccessibilityGranted
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        FinderCutManager.shared.$isAccessibilityGranted
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        FinderCutManager.shared.$cutFileNames
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        ScreenCaptureManager.shared.$isScreenRecordingGranted
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        AmbientSoundManager.shared.$isPlaying
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        SpeedTestManager.shared.$lastResult
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        SpeedTestManager.shared.$isRunning
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        SpeedTestManager.shared.$errorMessage
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeToFitContent() }
            }
            .store(in: &layoutCancellables)

        self.panel = newPanel
    }

    func togglePanel(anchorStatusButton: NSStatusBarButton? = nil) {
        setupIfNeeded()
        if isVisible {
            hidePanel(restoreFocus: true)
        } else {
            showPanel(anchorStatusButton: anchorStatusButton)
        }
    }

    func showPanel(anchorStatusButton: NSStatusBarButton? = nil) {
        setupIfNeeded()
        guard let panel = panel else { return }

        if PanelController.shared.isVisible {
            PanelController.shared.hidePanel(restoreFocus: false)
        }

        if let anchor = anchorStatusButton {
            lastStatusButton = anchor
        }

        let currentFront = NSWorkspace.shared.frontmostApplication
        if currentFront?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = currentFront
        }

        SuiteSettingsStore.shared.showModuleSettings = false
        WindowSnapManager.shared.refreshPermissionStatus()
        FinderCutManager.shared.refreshState()
        ScreenCaptureManager.shared.refreshPermissionStatus()
        SystemMonitorManager.shared.setHubVisible(true)

        let fittedH = computedFittingHeight()
        positionPanel(panel, height: fittedH, anchorStatusButton: anchorStatusButton ?? lastStatusButton)
        panel.makeKeyAndOrderFront(nil)
        installMonitors()
    }

    func hidePanel(restoreFocus: Bool) {
        removeMonitors()
        SystemMonitorManager.shared.setHubVisible(false)
        guard let panel = panel, panel.isVisible else { return }
        SuiteSettingsStore.shared.showModuleSettings = false
        SuiteSettingsStore.shared.isHubPinned = false
        panel.orderOut(nil)

        if restoreFocus, let prev = previousApp, !prev.isTerminated {
            prev.activate()
        }
    }

    func resizeToFitContent() {
        guard let panel = panel, panel.isVisible else { return }
        let newHeight = computedFittingHeight()
        let oldFrame = panel.frame
        guard abs(oldFrame.height - newHeight) > 1 else { return }

        // Garde le bord supérieur fixe sous la barre de menus
        let topY = oldFrame.maxY
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let minY = (screen?.visibleFrame.minY ?? 0) + 10
        let newOriginY = max(minY, topY - newHeight)

        let targetFrame = NSRect(x: oldFrame.origin.x, y: newOriginY, width: panelWidth, height: newHeight)
        panel.setFrame(targetFrame, display: true, animate: false)
    }

    private func computedFittingHeight() -> CGFloat {
        guard let host = hostingView else { return 440 }
        host.layoutSubtreeIfNeeded()
        let fitting = host.fittingSize
        let screenMax = (NSScreen.main?.visibleFrame.height ?? 820) - 28
        return min(screenMax, max(160, ceil(fitting.height)))
    }

    private func positionPanel(_ panel: NSPanel, height: CGFloat, anchorStatusButton: NSStatusBarButton?) {
        if let button = anchorStatusButton, let btnWindow = button.window {
            let btnFrameInScreen = btnWindow.convertToScreen(button.frame)
            let screen = btnWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            var x = round(btnFrameInScreen.midX - (panelWidth / 2))
            var y = round(btnFrameInScreen.minY - height - 6)

            x = max(visible.minX + 10, min(x, visible.maxX - panelWidth - 10))
            y = max(visible.minY + 10, min(y, visible.maxY - height - 10))

            panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: height), display: true)
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let x = max(visible.minX + 14, min(round(mouseLoc.x - (panelWidth / 2)), visible.maxX - panelWidth - 14))
        let y = max(visible.minY + 14, min(round(mouseLoc.y - (height * 0.35)), visible.maxY - height - 14))
        panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: height), display: true)
    }

    private func installMonitors() {
        removeMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.keyCode == 53 { // Escape
                if SuiteSettingsStore.shared.showModuleSettings {
                    SuiteSettingsStore.shared.showModuleSettings = false
                    self.resizeToFitContent()
                } else {
                    self.hidePanel(restoreFocus: true)
                }
                return nil
            }
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            if ImageConverterManager.shared.isFilePickerOpen || SuiteSettingsStore.shared.isHubPinned {
                return
            }
            if let panel = self.panel {
                let mouseLoc = NSEvent.mouseLocation
                if !panel.frame.contains(mouseLoc) {
                    self.hidePanel(restoreFocus: false)
                }
            }
        }
    }

    private func removeMonitors() {
        if let local = localKeyMonitor {
            NSEvent.removeMonitor(local)
            localKeyMonitor = nil
        }
        if let global = globalClickMonitor {
            NSEvent.removeMonitor(global)
            globalClickMonitor = nil
        }
    }
}
