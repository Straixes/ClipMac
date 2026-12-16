import AppKit
import SwiftUI

final class ClipboardFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false

        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }
}

final class PanelController {
    static let shared = PanelController()

    private var panel: ClipboardFloatingPanel?
    private var previousApp: NSRunningApplication?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?

    let panelWidth: CGFloat = 450
    let panelHeight: CGFloat = 585

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    private init() {}

    func setupIfNeeded() {
        guard panel == nil else { return }

        let rect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        let newPanel = ClipboardFloatingPanel(contentRect: rect)

        let rootView = HistoryPanelView(
            store: ClipboardStore.shared,
            onSelectItem: { [weak self] item, plainOnly in
                self?.confirmSelection(item, plainTextOnly: plainOnly)
            },
            onClose: { [weak self] in
                self?.hidePanel(restoreFocus: true)
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = rect
        newPanel.contentView = hostingView

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: newPanel,
            queue: .main
        ) { [weak self] _ in
            // Keep panel open if NSOpenPanel is open during Privacy app selection
            if ClipboardStore.shared.activeModal == .privacySettings {
                return
            }
            self?.hidePanel(restoreFocus: false)
        }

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

        if HubPanelController.shared.isVisible {
            HubPanelController.shared.hidePanel(restoreFocus: false)
        }

        let currentFront = NSWorkspace.shared.frontmostApplication
        if currentFront?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = currentFront
        }

        let store = ClipboardStore.shared
        store.purgeExpiredItems()
        store.searchQuery = ""
        store.selectedIndex = 0
        store.previewingItemID = nil
        store.activeModal = .none

        positionPanel(panel, anchorStatusButton: anchorStatusButton)

        panel.makeKeyAndOrderFront(nil)
        installMonitors()

        NotificationCenter.default.post(name: .clipMacPanelDidOpen, object: nil)
    }

    func hidePanel(restoreFocus: Bool) {
        removeMonitors()
        guard let panel = panel, panel.isVisible else { return }
        ClipboardStore.shared.previewingItemID = nil
        ClipboardStore.shared.activeModal = .none
        panel.orderOut(nil)

        if restoreFocus, let prev = previousApp, !prev.isTerminated {
            prev.activate()
        }
    }

    func confirmSelection(_ item: ClipboardItem, plainTextOnly: Bool = false) {
        ClipboardStore.shared.selectItemToClipboard(item, plainTextOnly: plainTextOnly)
        hidePanel(restoreFocus: true)
    }

    private func positionPanel(_ panel: NSPanel, anchorStatusButton: NSStatusBarButton?) {
        if let button = anchorStatusButton, let btnWindow = button.window {
            let btnFrameInScreen = btnWindow.convertToScreen(button.frame)
            let screen = btnWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            var x = btnFrameInScreen.midX - (panelWidth / 2)
            var y = btnFrameInScreen.minY - panelHeight - 8

            x = max(visible.minX + 12, min(x, visible.maxX - panelWidth - 12))
            y = max(visible.minY + 12, min(y, visible.maxY - panelHeight - 12))

            panel.setFrameOrigin(NSPoint(x: x, y: y))
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = mouseLoc.x - (panelWidth / 2)
        var y = mouseLoc.y - (panelHeight * 0.35)

        x = max(visible.minX + 16, min(x, visible.maxX - panelWidth - 16))
        y = max(visible.minY + 16, min(y, visible.maxY - panelHeight - 16))

        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installMonitors() {
        removeMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            return self.handleKeyDown(event)
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            if ClipboardStore.shared.activeModal == .privacySettings { return }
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

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let store = ClipboardStore.shared
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // When a modal (Editor, Folder Form, Privacy) is open, only intercept Escape (and Cmd+Return to save)
        if store.activeModal != .none {
            if event.keyCode == 53 { // Escape
                store.activeModal = .none
                return nil
            }
            if (event.keyCode == 36 || event.keyCode == 76) && flags == .command {
                switch store.activeModal {
                case .editor:
                    store.saveEditorModal()
                case .folderForm:
                    store.saveFolderModal()
                default:
                    store.activeModal = .none
                }
                return nil
            }
            return event
        }

        // Escape: close Quick Look -> clear search -> close panel
        if event.keyCode == 53 {
            if store.previewingItemID != nil {
                store.previewingItemID = nil
            } else if !store.searchQuery.isEmpty {
                store.searchQuery = ""
            } else {
                hidePanel(restoreFocus: true)
            }
            return nil
        }

        // Space (keyCode 49): Quick Look toggle when search is empty, Quick Look is already open, or Option+Space
        if event.keyCode == 49 {
            if store.previewingItemID != nil {
                store.previewingItemID = nil
                return nil
            }
            if flags == .option || (flags.isEmpty && store.searchQuery.isEmpty) {
                store.toggleQuickLookForSelected()
                return nil
            }
            return event
        }

        // Down arrow
        if event.keyCode == 125 {
            store.moveSelection(delta: 1)
            return nil
        }

        // Up arrow
        if event.keyCode == 126 {
            store.moveSelection(delta: -1)
            return nil
        }

        // Return / Keypad Enter (Shift+Return = Plain text only)
        if event.keyCode == 36 || event.keyCode == 76 {
            let plainOnly = flags.contains(.shift)
            if let previewItem = store.previewingItem {
                confirmSelection(previewItem, plainTextOnly: plainOnly)
                return nil
            }
            let list = store.filteredItems
            if store.selectedIndex >= 0 && store.selectedIndex < list.count {
                confirmSelection(list[store.selectedIndex], plainTextOnly: plainOnly)
            }
            return nil
        }

        // Cmd + 1...9 quick select (Cmd+Shift+1...9 = plain text)
        if (flags == .command || flags == [.command, .shift]),
           let chars = event.charactersIgnoringModifiers,
           let digit = Int(chars), (1...9).contains(digit) {
            let list = store.filteredItems
            let idx = digit - 1
            if idx < list.count {
                confirmSelection(list[idx], plainTextOnly: flags.contains(.shift))
            }
            return nil
        }

        // Cmd + P toggle pin
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "p" {
            let list = store.filteredItems
            if store.selectedIndex >= 0 && store.selectedIndex < list.count {
                store.togglePin(list[store.selectedIndex])
            }
            return nil
        }

        // Cmd + E edit selected item
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "e" {
            let list = store.filteredItems
            if store.selectedIndex >= 0 && store.selectedIndex < list.count {
                store.openEditor(for: list[store.selectedIndex])
            }
            return nil
        }

        // Cmd + N create new pinned snippet
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "n" {
            store.openNewSnippetModal()
            return nil
        }

        // Cmd + Backspace delete selected
        if flags == .command, event.keyCode == 51 {
            let list = store.filteredItems
            if store.selectedIndex >= 0 && store.selectedIndex < list.count {
                store.deleteItem(list[store.selectedIndex])
            }
            return nil
        }

        return event
    }
}

extension Notification.Name {
    static let clipMacPanelDidOpen = Notification.Name("clipMacPanelDidOpen")
}
