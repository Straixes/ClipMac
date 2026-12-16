import Foundation
import AppKit
import Carbon
import Combine
import ApplicationServices

/// Fenêtre HUD ultra-discrète (non-activante, transparente aux clics) partagée par les utilitaires ClipMac
final class CutToastHUDController {
    static let shared = CutToastHUDController()

    private var panel: NSPanel?
    private var labelField: NSTextField?
    private var iconView: NSImageView?
    private var hideWorkItem: DispatchWorkItem?

    private init() {}

    func show(message: String, symbolName: String = "scissors", duration: TimeInterval = 1.55) {
        DispatchQueue.main.async {
            self.present(message: message, symbolName: symbolName, duration: duration)
        }
    }

    private func present(message: String, symbolName: String, duration: TimeInterval) {
        hideWorkItem?.cancel()

        let hud = ensurePanel()
        if let iv = iconView {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            iv.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg)
        }
        labelField?.stringValue = message
        labelField?.sizeToFit()

        let textWidth = labelField?.frame.width ?? 120
        let totalWidth = min(460, max(170, ceil(textWidth) + 54))
        let totalHeight: CGFloat = 34

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let originX = round(visible.midX - totalWidth / 2)
        let originY = round(visible.minY + 44)
        hud.setFrame(NSRect(x: originX, y: originY, width: totalWidth, height: totalHeight), display: true)

        if let content = hud.contentView {
            content.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)
            iconView?.frame = NSRect(x: 14, y: (totalHeight - 16) / 2, width: 16, height: 16)
            labelField?.frame = NSRect(x: 36, y: (totalHeight - 17) / 2, width: totalWidth - 48, height: 17)
        }

        hud.alphaValue = 0
        hud.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            hud.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.24
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 34),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false

        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 240, height: 34))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 17
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.8
        effect.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor

        let iv = NSImageView(frame: NSRect(x: 14, y: 9, width: 16, height: 16))
        iv.contentTintColor = NSColor(calibratedRed: 0.94, green: 0.54, blue: 0.20, alpha: 1.0)
        iv.imageScaling = .scaleProportionallyDown

        let tf = NSTextField(labelWithString: "")
        tf.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        tf.textColor = .labelColor
        tf.lineBreakMode = .byTruncatingMiddle
        tf.alignment = .left

        effect.addSubview(iv)
        effect.addSubview(tf)
        p.contentView = effect

        self.panel = p
        self.iconView = iv
        self.labelField = tf
        return p
    }
}

/// Active le couper-coller natif de fichiers dans le Finder via ⌘X puis ⌘V (converti en ⌘C puis ⌘⌥V).
/// Laisse 100 % intacts les couper-coller de texte (dans toutes les apps ainsi que lors du renommage/recherche dans le Finder).
final class FinderCutManager: ObservableObject {
    static let shared = FinderCutManager()

    private static let finderBundleID = "com.apple.finder"
    private static let syntheticEventTag: Int64 = 0x434C4D43 // 'CLMC'
    private static let permissionFallbackHotKeyID: UInt32 = 205
    private static let axMenuOptionModifier: Int = 2 // 1 << 1 (kAXMenuItemModifierOption)

    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isTapActive: Bool = false
    @Published private(set) var cutFileNames: [String] = []
    @Published var statusFeedback: String? = nil

    /// Permet d'activer/mettre en pause rapidement le couper-coller sans masquer le module
    @Published var isActive: Bool {
        didSet {
            UserDefaults.standard.set(isActive, forKey: "finderCut.isActive")
            syncEventTap()
        }
    }

    /// Affiche un petit bandeau discret lors du ⌘X dans le Finder
    @Published var showHUD: Bool {
        didSet {
            UserDefaults.standard.set(showHUD, forKey: "finderCut.showHUD")
        }
    }

    /// Joue un retour sonore discret lors du ⌘X dans le Finder
    @Published var playSound: Bool {
        didSet {
            UserDefaults.standard.set(playSound, forKey: "finderCut.playSound")
        }
    }

    private var isModuleEnabled: Bool = true
    private var isDeleteToTrashEnabled: Bool = true
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionPollTimer: Timer?
    private var feedbackWorkItem: DispatchWorkItem?
    private var verifyCutWorkItem: DispatchWorkItem?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var isFallbackHotKeyRegistered: Bool = false

    /// ChangeCount du presse-papiers associé au dernier ⌘X réussi dans le Finder
    private var cutPasteboardChangeCount: Int? = nil
    /// Vrai pendant le court délai où le ⌘C synthétique copie les fichiers dans le presse-papiers
    private(set) var isAwaitingCutCopy: Bool = false
    /// Dernier changeCount généré par un couper Finder (pour éviter d'encombrer l'historique presse-papiers)
    private var ignoredCutChangeCount: Int? = nil

    var hasPendingCut: Bool {
        guard let expectedCount = cutPasteboardChangeCount else { return false }
        return NSPasteboard.general.changeCount == expectedCount && !cutFileNames.isEmpty
    }

    var cutSummaryTitle: String {
        guard let first = cutFileNames.first else { return "" }
        if cutFileNames.count == 1 {
            return first
        }
        return "\(first) +\(cutFileNames.count - 1)"
    }

    private init() {
        if UserDefaults.standard.object(forKey: "finderCut.isActive") != nil {
            self.isActive = UserDefaults.standard.bool(forKey: "finderCut.isActive")
        } else {
            self.isActive = true
        }
        if UserDefaults.standard.object(forKey: "finderCut.showHUD") != nil {
            self.showHUD = UserDefaults.standard.bool(forKey: "finderCut.showHUD")
        } else {
            self.showHUD = true
        }
        if UserDefaults.standard.object(forKey: "finderCut.playSound") != nil {
            self.playSound = UserDefaults.standard.bool(forKey: "finderCut.playSound")
        } else {
            self.playSound = false
        }

        refreshPermissionStatus()
        installWorkspaceObservers()
    }

    deinit {
        stop()
    }

    // MARK: - Cycle de vie du module

    private var shouldRunTap: Bool {
        (isModuleEnabled && isActive) || isDeleteToTrashEnabled
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled {
            clearCutState()
        }
        syncEventTap()
    }

    func setDeleteToTrashEnabled(_ enabled: Bool) {
        isDeleteToTrashEnabled = enabled
        syncEventTap()
    }

    func stop() {
        stopPermissionPollTimer()
        unregisterPermissionFallbackHotKey()
        teardownEventTap()
        clearCutState()
    }

    func refreshState() {
        refreshPermissionStatus()
        syncEventTap()
        validatePendingCutAgainstPasteboard()
    }

    func refreshPermissionStatus() {
        isAccessibilityGranted = AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        isAccessibilityGranted = trusted

        if trusted {
            syncEventTap()
        } else {
            startPermissionPollTimer()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func cancelPendingCut() {
        guard cutPasteboardChangeCount != nil || !cutFileNames.isEmpty else { return }
        clearCutState(feedback: "Couper annulé")
    }

    // MARK: - Coordination avec ClipboardStore

    func shouldIgnorePasteboardChange(_ changeCount: Int) -> Bool {
        if let ignored = ignoredCutChangeCount, ignored == changeCount {
            return true
        }
        return false
    }

    func handleExternalPasteboardChange(_ newChangeCount: Int) {
        if let expected = cutPasteboardChangeCount, newChangeCount != expected {
            clearCutState()
        }
    }

    // MARK: - Détection de premier plan Finder (pour guider l'utilisateur si Accessibilité manque)

    private func installWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let actObs = nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncPermissionFallbackHotKey()
        }
        let deactObs = nc.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncPermissionFallbackHotKey()
        }
        workspaceObservers = [actObs, deactObs]
    }

    /// Si l'Accessibilité n'est pas encore accordée (ex. après mise à jour du binaire), intercepte ⌘X
    /// uniquement dans le Finder via Carbon pour afficher immédiatement une explication claire au lieu d'échouer en silence.
    private func syncPermissionFallbackHotKey() {
        let shouldRegisterFallback = shouldRunTap
            && !isAccessibilityGranted
            && (NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderBundleID)

        if shouldRegisterFallback {
            guard !isFallbackHotKeyRegistered else { return }
            let xKeyCode = UInt32(virtualKeyCode(for: "x", fallback: kVK_ANSI_X))
            HotKeyManager.shared.registerCustom(
                id: Self.permissionFallbackHotKeyID,
                keyCode: xKeyCode,
                carbonModifiers: UInt32(cmdKey)
            ) { [weak self] in
                guard let self = self else { return }
                self.refreshPermissionStatus()
                if self.isAccessibilityGranted {
                    self.unregisterPermissionFallbackHotKey()
                    self.syncEventTap()
                    return
                }
                CutToastHUDController.shared.show(
                    message: "Autorise ClipMac dans Accessibilité (désactive puis réactive le bouton)",
                    symbolName: "lock.shield",
                    duration: 3.2
                )
                self.requestAccessibilityPermission()
            }
            isFallbackHotKeyRegistered = true
        } else {
            unregisterPermissionFallbackHotKey()
        }
    }

    private func unregisterPermissionFallbackHotKey() {
        if isFallbackHotKeyRegistered {
            HotKeyManager.shared.unregister(id: Self.permissionFallbackHotKeyID)
            isFallbackHotKeyRegistered = false
        }
    }

    // MARK: - Gestion du CGEventTap

    private func syncEventTap() {
        refreshPermissionStatus()

        guard shouldRunTap else {
            stopPermissionPollTimer()
            unregisterPermissionFallbackHotKey()
            teardownEventTap()
            clearCutState()
            recordDiagnostic("disabled")
            return
        }

        guard isAccessibilityGranted else {
            teardownEventTap()
            syncPermissionFallbackHotKey()
            startPermissionPollTimer()
            recordDiagnostic("awaiting_accessibility")
            return
        }

        stopPermissionPollTimer()
        unregisterPermissionFallbackHotKey()

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            isTapActive = CGEvent.tapIsEnabled(tap: tap)
            recordDiagnostic("tap_active=\(isTapActive)")
            return
        }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon = refcon else {
                return Unmanaged.passUnretained(event)
            }
            let manager = Unmanaged<FinderCutManager>.fromOpaque(refcon).takeUnretainedValue()
            return manager.handleEventTap(proxy: proxy, type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) else {
            isTapActive = false
            syncPermissionFallbackHotKey()
            startPermissionPollTimer()
            recordDiagnostic("tap_create_failed")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isTapActive = CGEvent.tapIsEnabled(tap: tap)
        recordDiagnostic("tap_created_active=\(self.isTapActive)")
    }

    private func teardownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        isTapActive = false
    }

    private func startPermissionPollTimer() {
        guard permissionPollTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.refreshPermissionStatus()
            if self.isAccessibilityGranted {
                self.stopPermissionPollTimer()
                self.unregisterPermissionFallbackHotKey()
                self.syncEventTap()
                if self.isTapActive {
                    CutToastHUDController.shared.show(
                        message: "Couper-coller Finder activé (⌘X puis ⌘V)",
                        symbolName: "checkmark.circle.fill",
                        duration: 2.0
                    )
                }
            }
        }
        timer.tolerance = 0.3
        permissionPollTimer = timer
    }

    private func stopPermissionPollTimer() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
    }

    private func recordDiagnostic(_ status: String) {
        UserDefaults.standard.set(status, forKey: "finderCut.diag")
    }

    // MARK: - Interception clavier dans le Finder

    private func handleEventTap(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap, shouldRunTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown, shouldRunTap else {
            return Unmanaged.passUnretained(event)
        }

        // Ne jamais ré-intercepter nos événements synthétiques
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        let relevantMask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        let mods = event.flags.intersection(relevantMask)
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))

        // Touche Retour arrière (⌫) ou Suppr (⌦) sans modificateur dans le Finder → Placer dans la corbeille (⌘⌫)
        if mods.isEmpty && (keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) {
            guard isDeleteToTrashEnabled,
                  let frontApp = NSWorkspace.shared.frontmostApplication,
                  frontApp.bundleIdentifier == Self.finderBundleID else {
                return Unmanaged.passUnretained(event)
            }
            let finderPID = frontApp.processIdentifier
            // Ne jamais intercepter lors d'un renommage, recherche, Aller au dossier ou boîte de dialogue
            if isTextInputFocused(in: finderPID) || isModalDialogOrSheetFocused(in: finderPID) {
                return Unmanaged.passUnretained(event)
            }
            // Bloque l'auto-répétition pour ne pas supprimer plusieurs fichiers par inadvertance en gardant ⌫ appuyé
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                return nil
            }
            DispatchQueue.main.async { [weak self] in
                self?.performFinderMoveToTrash()
            }
            return nil
        }

        // Échap sans modificateur annule un couper en attente dans le Finder
        if mods.isEmpty && keyCode == kVK_Escape {
            if isModuleEnabled, isActive, cutPasteboardChangeCount != nil,
               NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderBundleID {
                clearCutState(feedback: "Couper annulé")
                if showHUD {
                    CutToastHUDController.shared.show(message: "Couper annulé", symbolName: "xmark.circle", duration: 1.1)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // La suite concerne uniquement le couper-coller (⌘ seul, sans ⇧ / ⌥ / ⌃)
        guard isModuleEnabled, isActive, mods == .maskCommand else {
            return Unmanaged.passUnretained(event)
        }

        // Uniquement quand le Finder est au premier plan (toutes les autres apps gardent ⌘X / ⌘V 100 % natifs)
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier == Self.finderBundleID else {
            return Unmanaged.passUnretained(event)
        }

        guard let letter = resolveCommandLetter(from: event, keyCode: keyCode) else {
            return Unmanaged.passUnretained(event)
        }

        let finderPID = frontApp.processIdentifier
        let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        switch letter {
        case "c":
            if cutPasteboardChangeCount != nil {
                clearCutState()
            }
            return Unmanaged.passUnretained(event)

        case "x":
            // Si un champ texte est actif (renommage, recherche, Aller au dossier…) OU si le menu Édition → Couper
            // du Finder est actif (sélection de texte), on laisse le couper de texte natif s'exécuter normalement.
            if isEditingTextInFinder(pid: finderPID) {
                return Unmanaged.passUnretained(event)
            }
            if isAutoRepeat {
                return nil
            }
            DispatchQueue.main.async { [weak self] in
                self?.performFinderCutCopy(finderPID: finderPID)
            }
            return nil

        case "v":
            guard cutPasteboardChangeCount != nil else {
                return Unmanaged.passUnretained(event)
            }
            guard isPendingCutStillValid() else {
                clearCutState()
                return Unmanaged.passUnretained(event)
            }
            // Ne jamais transformer ⌘V lors de l'édition d'un texte dans le Finder
            if isTextInputFocused(in: finderPID) {
                return Unmanaged.passUnretained(event)
            }
            if isAutoRepeat {
                return nil
            }

            let movedCount = cutFileNames.count
            clearCutState(feedback: movedCount == 1 ? "1 élément déplacé" : "\(movedCount) éléments déplacés")

            DispatchQueue.main.async { [weak self] in
                self?.performFinderMovePaste(finderPID: finderPID)
            }
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Exécution du couper (⌘X → Copier les fichiers sélectionnés)

    private func performFinderCutCopy(finderPID: pid_t) {
        verifyCutWorkItem?.cancel()
        let beforeChangeCount = NSPasteboard.general.changeCount
        isAwaitingCutCopy = true

        // 1. Tente d'abord d'actionner directement Édition → Copier dans le Finder via AXUIElement
        //    (indépendant de la disposition clavier AZERTY/QWERTY). Sinon envoie ⌘C annoté.
        let triggeredViaMenu = triggerFinderEditMenuItem(pid: finderPID, cmdChar: "C", cmdModifiers: 0)
        if !triggeredViaMenu {
            let copyKeyCode = virtualKeyCode(for: "c", fallback: kVK_ANSI_C)
            simulateAnnotatedKeystroke(virtualKey: copyKeyCode, flags: .maskCommand, withOptionTransition: false)
        }

        scheduleCutVerification(finderPID: finderPID, beforeChangeCount: beforeChangeCount, usedMenu: triggeredViaMenu, attempt: 1)
    }

    private func scheduleCutVerification(finderPID: pid_t, beforeChangeCount: Int, usedMenu: Bool, attempt: Int) {
        let delay: TimeInterval = (attempt == 1) ? 0.06 : 0.14
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let pb = NSPasteboard.general
            let nowCount = pb.changeCount

            if nowCount != beforeChangeCount {
                self.isAwaitingCutCopy = false
                guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                      !urls.isEmpty else {
                    self.recordDiagnostic("cut_no_file_urls")
                    return
                }

                let names = urls.map { $0.lastPathComponent }
                self.cutPasteboardChangeCount = nowCount
                self.ignoredCutChangeCount = nowCount
                self.cutFileNames = names
                self.recordDiagnostic("cut_staged_\(names.count)")

                let count = names.count
                let hudText = (count == 1)
                    ? "Coupé : \(names[0]) · ⌘V pour déplacer"
                    : "\(count) éléments coupés · ⌘V pour déplacer"

                self.postFeedback(count == 1 ? "1 élément prêt à déplacer" : "\(count) éléments prêts à déplacer")
                if self.showHUD {
                    CutToastHUDController.shared.show(message: hudText, symbolName: "scissors")
                }
                if self.playSound {
                    NSSound(named: NSSound.Name("Tink"))?.play()
                }
            } else if attempt == 1 {
                // Si le menu AX n'avait pas déclenché la copie, on force un ⌘C clavier annoté en secours
                if usedMenu {
                    let copyKeyCode = self.virtualKeyCode(for: "c", fallback: kVK_ANSI_C)
                    self.simulateAnnotatedKeystroke(virtualKey: copyKeyCode, flags: .maskCommand, withOptionTransition: false)
                }
                self.scheduleCutVerification(finderPID: finderPID, beforeChangeCount: beforeChangeCount, usedMenu: false, attempt: 2)
            } else {
                self.isAwaitingCutCopy = false
                self.recordDiagnostic("cut_nothing_selected")
            }
        }
        verifyCutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Suppression vers la corbeille (⌫ → ⌘⌫ natif du Finder)

    private func performFinderMoveToTrash() {
        simulateAnnotatedKeystroke(
            virtualKey: kVK_Delete,
            flags: .maskCommand,
            withOptionTransition: false
        )
        recordDiagnostic("trash_via_cmd_delete")
    }

    // MARK: - Exécution du déplacement (⌘V → Déplacer l'élément ici / ⌘⌥V)

    private func performFinderMovePaste(finderPID: pid_t) {
        // Dans le Finder, "Déplacer l'élément ici" est un élément alternatif qui exige l'état Option (⌥) actif :
        // on simule donc proprement ⌥ enfoncé + ⌘⌥V + ⌥ relâché via cghidEventTap.
        let pasteKeyCode = virtualKeyCode(for: "v", fallback: kVK_ANSI_V)
        simulateAnnotatedKeystroke(
            virtualKey: pasteKeyCode,
            flags: [.maskCommand, .maskAlternate],
            withOptionTransition: true
        )
        recordDiagnostic("move_via_cmd_opt_v")
    }

    private func simulateAnnotatedKeystroke(virtualKey: Int, flags: CGEventFlags, withOptionTransition: Bool) {
        let source = CGEventSource(stateID: .combinedSessionState)

        if withOptionTransition,
           let optDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Option), keyDown: true) {
            optDown.type = .flagsChanged
            optDown.flags = [.maskCommand, .maskAlternate]
            optDown.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            optDown.post(tap: .cghidEventTap)
        }

        if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(virtualKey), keyDown: true),
           let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(virtualKey), keyDown: false) {
            keyDown.flags = flags
            keyUp.flags = flags
            keyDown.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            keyUp.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)

            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }

        if withOptionTransition,
           let optUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Option), keyDown: false) {
            optUp.type = .flagsChanged
            optUp.flags = .maskCommand
            optUp.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            optUp.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Inspection & Action sur le menu Édition du Finder (AXUIElement)

    /// Recherche un élément du menu Édition du Finder par son raccourci (ex: "C" mod 0, "V" mod Option=2, "X" mod 0)
    private func findFinderEditMenuItem(pid: pid_t, cmdChar: String, cmdModifiers: Int) -> (element: AXUIElement, isEnabled: Bool)? {
        let appAX = AXUIElementCreateApplication(pid)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appAX, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let rawMenuBar = menuBarRef else {
            return nil
        }
        let menuBar = rawMenuBar as! AXUIElement

        var barChildrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &barChildrenRef) == .success,
              let barItems = barChildrenRef as? [AXUIElement],
              !barItems.isEmpty else {
            return nil
        }

        // Dans le Finder, "Édition" ("Edit") est à l'index 3 (=0, Finder=1, Fichier=2, Édition=3).
        // On teste l'index 3 en priorité, puis les menus voisins par sécurité.
        var candidateIndices: [Int] = []
        if barItems.count > 3 { candidateIndices.append(3) }
        for idx in 1..<min(barItems.count, 7) where idx != 3 {
            candidateIndices.append(idx)
        }

        let targetUpper = cmdChar.uppercased()

        for idx in candidateIndices {
            let barItem = barItems[idx]
            var subMenuRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(barItem, kAXChildrenAttribute as CFString, &subMenuRef) == .success,
                  let subMenus = subMenuRef as? [AXUIElement],
                  let menu = subMenus.first else {
                continue
            }

            var itemsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                  let menuItems = itemsRef as? [AXUIElement] else {
                continue
            }

            for item in menuItems {
                var charRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, kAXMenuItemCmdCharAttribute as CFString, &charRef) == .success,
                      let itemChar = charRef as? String,
                      itemChar.uppercased() == targetUpper else {
                    continue
                }

                var modRef: CFTypeRef?
                var itemMod = 0
                if AXUIElementCopyAttributeValue(item, kAXMenuItemCmdModifiersAttribute as CFString, &modRef) == .success,
                   let num = modRef as? NSNumber {
                    itemMod = num.intValue
                }

                if itemMod == cmdModifiers {
                    var enabledRef: CFTypeRef?
                    var enabled = false
                    if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                       let b = enabledRef as? Bool {
                        enabled = b
                    }
                    return (item, enabled)
                }
            }
        }
        return nil
    }

    private func triggerFinderEditMenuItem(pid: pid_t, cmdChar: String, cmdModifiers: Int) -> Bool {
        guard let found = findFinderEditMenuItem(pid: pid, cmdChar: cmdChar, cmdModifiers: cmdModifiers),
              found.isEnabled else {
            return false
        }
        return AXUIElementPerformAction(found.element, kAXPressAction as CFString) == .success
    }

    // MARK: - Détection d'édition de texte (ne jamais gêner le couper-coller de texte)

    private func isEditingTextInFinder(pid: pid_t) -> Bool {
        if isTextInputFocused(in: pid) {
            return true
        }
        // Dans le Finder, Édition → Couper (⌘X) est grisé pour les fichiers et activé uniquement pour le texte !
        if let cutMenu = findFinderEditMenuItem(pid: pid, cmdChar: "X", cmdModifiers: 0),
           cutMenu.isEnabled {
            return true
        }
        return false
    }

    private func isTextInputFocused(in pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        var focusedRef: CFTypeRef?
        var err = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedRef)

        if err != .success || focusedRef == nil {
            let systemWide = AXUIElementCreateSystemWide()
            err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        }

        guard err == .success, let rawFocused = focusedRef else {
            return false
        }

        let focusedElement = rawFocused as! AXUIElement

        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(focusedElement, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String {
            let textRoles: Set<String> = [
                kAXTextFieldRole as String,
                kAXTextAreaRole as String,
                kAXComboBoxRole as String,
                "AXSearchField",
                "AXWebArea"
            ]
            if textRoles.contains(role) {
                // Vérifie que ce n'est pas une cellule de nom de fichier en lecture seule dans une liste Finder
                var editableRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(focusedElement, "AXEditable" as CFString, &editableRef) == .success,
                   let isEditable = editableRef as? Bool {
                    return isEditable
                }
                return true
            }
        }

        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(focusedElement, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String,
           subrole == "AXSearchField" || subrole == "AXSecureTextField" {
            return true
        }

        // Sécurité supplémentaire : seuls les champs de texte exposent une sélection de texte active
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           rangeRef != nil {
            var editableRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(focusedElement, "AXEditable" as CFString, &editableRef) == .success,
               let isEditable = editableRef as? Bool {
                return isEditable
            }
            return true
        }

        return false
    }

    private func isModalDialogOrSheetFocused(in pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let rawWin = winRef else {
            return false
        }
        let winElement = rawWin as! AXUIElement

        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(winElement, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String,
           role == "AXSheet" {
            return true
        }

        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(winElement, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String {
            let dialogSubroles: Set<String> = ["AXDialog", "AXSystemDialog", "AXSheet"]
            if dialogSubroles.contains(subrole) {
                return true
            }
        }
        return false
    }

    // MARK: - État du couper & clavier multi-dispositions

    private func isPendingCutStillValid() -> Bool {
        guard let expectedCount = cutPasteboardChangeCount else { return false }
        let pb = NSPasteboard.general
        guard pb.changeCount == expectedCount else { return false }
        guard let types = pb.types, types.contains(.fileURL) else { return false }
        return true
    }

    private func validatePendingCutAgainstPasteboard() {
        if cutPasteboardChangeCount != nil && !isPendingCutStillValid() {
            clearCutState()
        }
    }

    private func clearCutState(feedback: String? = nil) {
        verifyCutWorkItem?.cancel()
        verifyCutWorkItem = nil
        isAwaitingCutCopy = false
        cutPasteboardChangeCount = nil
        if !cutFileNames.isEmpty {
            cutFileNames = []
        }
        if let msg = feedback {
            postFeedback(msg)
        }
    }

    private func resolveCommandLetter(from event: CGEvent, keyCode: Int) -> String? {
        if let nsEvent = NSEvent(cgEvent: event),
           let chars = nsEvent.charactersIgnoringModifiers?.lowercased(),
           chars.count == 1 {
            return chars
        }
        switch keyCode {
        case kVK_ANSI_X: return "x"
        case kVK_ANSI_C: return "c"
        case kVK_ANSI_V: return "v"
        default: return nil
        }
    }

    private func virtualKeyCode(for target: String, fallback: Int) -> Int {
        guard let inputSource = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayoutData = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return fallback
        }
        let data = Unmanaged<CFData>.fromOpaque(rawLayoutData).takeUnretainedValue() as Data
        return data.withUnsafeBytes { rawBuf -> Int in
            guard let layoutPtr = rawBuf.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return fallback
            }
            let keyboardType = UInt32(LMGetKbdType())
            for code in 0..<128 {
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var actualLen: Int = 0
                let status = UCKeyTranslate(
                    layoutPtr,
                    UInt16(code),
                    UInt16(kUCKeyActionDown),
                    0,
                    keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &actualLen,
                    &chars
                )
                if status == noErr, actualLen == 1 {
                    let s = String(utf16CodeUnits: chars, count: actualLen).lowercased()
                    if s == target {
                        return code
                    }
                }
            }
            return fallback
        }
    }

    private func postFeedback(_ message: String) {
        feedbackWorkItem?.cancel()
        statusFeedback = message
        let work = DispatchWorkItem { [weak self] in
            self?.statusFeedback = nil
        }
        feedbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}
