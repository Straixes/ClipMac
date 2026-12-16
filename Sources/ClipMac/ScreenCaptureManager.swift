import Foundation
import AppKit
import Carbon
import Combine
import CoreGraphics
import ScreenCaptureKit
import Vision

enum ScreenshotShortcutPreset: String, CaseIterable, Identifiable {
    case cmdShiftS = "cmdShiftS"
    case cmdShift2 = "cmdShift2"
    case ctrlShiftS = "ctrlShiftS"
    case optShiftS = "optShiftS"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cmdShiftS: return "⌘ + ⇧ + S"
        case .cmdShift2: return "⌘ + ⇧ + 2"
        case .ctrlShiftS: return "⌃ + ⇧ + S"
        case .optShiftS: return "⌥ + ⇧ + S"
        }
    }

    var compactLabel: String {
        label.replacingOccurrences(of: " + ", with: "")
    }

    var keyCode: UInt32 {
        switch self {
        case .cmdShiftS, .ctrlShiftS, .optShiftS:
            return UInt32(kVK_ANSI_S)
        case .cmdShift2:
            return UInt32(kVK_ANSI_2)
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .cmdShiftS, .cmdShift2:
            return UInt32(cmdKey | shiftKey)
        case .ctrlShiftS:
            return UInt32(controlKey | shiftKey)
        case .optShiftS:
            return UInt32(optionKey | shiftKey)
        }
    }
}

enum ScreenCaptureMode {
    case image
    case ocrText
}

// MARK: - Fenêtre & Vue plein écran de sélection à la volée

private final class ScreenSelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(screenFrame: NSRect) {
        super.init(
            contentRect: screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
    }
}

private final class ScreenSelectionOverlayView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    private let frozenCGImage: CGImage
    private let frozenNSImage: NSImage
    private let pixelScaleX: CGFloat
    private let pixelScaleY: CGFloat
    private let defaultMode: ScreenCaptureMode

    var onSelectionFinished: ((CGRect, ScreenCaptureMode) -> Void)?
    var onSelectionCancelled: (() -> Void)?
    var onMouseEnteredScreen: (() -> Void)?

    private var hoverPoint: CGPoint? = nil
    private var anchorPoint: CGPoint? = nil
    private var currentPoint: CGPoint? = nil
    private var lastDragPoint: CGPoint? = nil

    var isSpacePressed: Bool = false
    var isShiftPressed: Bool = false {
        didSet { if oldValue != isShiftPressed { needsDisplay = true } }
    }
    var isOptionPressed: Bool = false {
        didSet { if oldValue != isOptionPressed { needsDisplay = true } }
    }

    private var trackingAreaRef: NSTrackingArea?
    private let warmAmber = NSColor(calibratedRed: 0.94, green: 0.54, blue: 0.20, alpha: 1.0)

    init(frame: NSRect, cgImage: CGImage, mode: ScreenCaptureMode) {
        self.frozenCGImage = cgImage
        let nsImg = NSImage(cgImage: cgImage, size: frame.size)
        self.frozenNSImage = nsImg
        self.pixelScaleX = frame.width > 0 ? CGFloat(cgImage.width) / frame.width : 2.0
        self.pixelScaleY = frame.height > 0 ? CGFloat(cgImage.height) / frame.height : 2.0
        self.defaultMode = mode
        super.init(frame: NSRect(origin: .zero, size: frame.size))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isDraggingSelection: Bool {
        anchorPoint != nil && currentPoint != nil
    }

    private var effectiveMode: ScreenCaptureMode {
        if defaultMode == .ocrText {
            return .ocrText
        }
        return isOptionPressed ? .ocrText : .image
    }

    private var currentSelectionRect: CGRect? {
        guard let a = anchorPoint, let c = currentPoint else { return nil }
        var dx = c.x - a.x
        var dy = c.y - a.y

        if isShiftPressed {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }

        let targetX = a.x + dx
        let targetY = a.y + dy

        let minX = max(0, min(a.x, targetX))
        let minY = max(0, min(a.y, targetY))
        let maxX = min(bounds.width, max(a.x, targetX))
        let maxY = min(bounds.height, max(a.y, targetY))

        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.crosshair.set()
        onMouseEnteredScreen?()
        hoverPoint = clampedPoint(from: event)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        if !isDraggingSelection {
            hoverPoint = nil
            needsDisplay = true
        }
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        if !isDraggingSelection {
            hoverPoint = clampedPoint(from: event)
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onSelectionCancelled?()
    }

    override func mouseDown(with event: NSEvent) {
        NSCursor.crosshair.set()
        updateModifierFlags(event.modifierFlags)
        let pt = clampedPoint(from: event)
        anchorPoint = pt
        currentPoint = pt
        lastDragPoint = pt
        hoverPoint = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        NSCursor.crosshair.set()
        updateModifierFlags(event.modifierFlags)
        let pt = clampedPoint(from: event)

        if isSpacePressed, let prev = lastDragPoint, let a = anchorPoint, let c = currentPoint {
            var deltaX = pt.x - prev.x
            var deltaY = pt.y - prev.y

            let minX = min(a.x, c.x)
            let maxX = max(a.x, c.x)
            let minY = min(a.y, c.y)
            let maxY = max(a.y, c.y)

            if minX + deltaX < 0 { deltaX = -minX }
            if maxX + deltaX > bounds.width { deltaX = bounds.width - maxX }
            if minY + deltaY < 0 { deltaY = -minY }
            if maxY + deltaY > bounds.height { deltaY = bounds.height - maxY }

            anchorPoint = CGPoint(x: a.x + deltaX, y: a.y + deltaY)
            currentPoint = CGPoint(x: c.x + deltaX, y: c.y + deltaY)
        } else {
            currentPoint = pt
        }

        lastDragPoint = pt
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        updateModifierFlags(event.modifierFlags)
        currentPoint = clampedPoint(from: event)

        guard let rect = currentSelectionRect, rect.width >= 4, rect.height >= 4 else {
            onSelectionCancelled?()
            return
        }
        onSelectionFinished?(rect, effectiveMode)
    }

    func updateModifierFlags(_ flags: NSEvent.ModifierFlags) {
        isShiftPressed = flags.contains(.shift)
        isOptionPressed = flags.contains(.option)
    }

    private func clampedPoint(from event: NSEvent) -> CGPoint {
        let raw = convert(event.locationInWindow, from: nil)
        return CGPoint(
            x: max(0, min(bounds.width, raw.x)),
            y: max(0, min(bounds.height, raw.y))
        )
    }

    // MARK: - Rendu haute fréquence (image figée + découpe lumineuse + dimensions en direct)

    override func draw(_ dirtyRect: NSRect) {
        frozenNSImage.draw(
            in: bounds,
            from: .zero,
            operation: .copy,
            fraction: 1.0,
            respectFlipped: true,
            hints: nil
        )

        if let sel = currentSelectionRect, sel.width >= 1, sel.height >= 1 {
            // Voile sombre tout autour de la zone sélectionnée (intérieur 100 % net et lumineux)
            let maskPath = NSBezierPath()
            maskPath.windingRule = .evenOdd
            maskPath.appendRect(bounds)
            maskPath.appendRect(sel)
            NSColor.black.withAlphaComponent(0.38).setFill()
            maskPath.fill()

            let isOCR = (effectiveMode == .ocrText)
            let accent = isOCR ? warmAmber : NSColor.white

            // Double contour (contraste parfait sur fond blanc comme sur fond noir)
            let outerBorder = NSBezierPath(rect: sel.insetBy(dx: -0.75, dy: -0.75))
            outerBorder.lineWidth = 2.2
            NSColor.black.withAlphaComponent(0.45).setStroke()
            outerBorder.stroke()

            let innerBorder = NSBezierPath(rect: sel)
            innerBorder.lineWidth = 1.5
            accent.setStroke()
            innerBorder.stroke()

            // Repères d'angles façon viseur photo quand le rectangle s'agrandit
            if sel.width >= 24 && sel.height >= 24 {
                drawCornerBrackets(for: sel, color: accent)
            }

            // Pastille de dimensions en direct (ex: "842 × 460 px" ou "OCR · 842 × 460 px")
            drawDimensionsBadge(for: sel, isOCR: isOCR)
        } else {
            // Avant le clic : léger voile + réticule fin + bandeau d'aide discret
            NSColor.black.withAlphaComponent(0.24).setFill()
            bounds.fill(using: .sourceOver)

            if let hp = hoverPoint {
                drawCrosshairGuides(at: hp)
            }
            drawTopHintBanner()
        }
    }

    private func drawCrosshairGuides(at pt: CGPoint) {
        NSColor.white.withAlphaComponent(0.32).setStroke()

        let vLine = NSBezierPath()
        vLine.lineWidth = 0.8
        vLine.move(to: CGPoint(x: round(pt.x) + 0.5, y: 0))
        vLine.line(to: CGPoint(x: round(pt.x) + 0.5, y: bounds.height))
        vLine.stroke()

        let hLine = NSBezierPath()
        hLine.lineWidth = 0.8
        hLine.move(to: CGPoint(x: 0, y: round(pt.y) + 0.5))
        hLine.line(to: CGPoint(x: bounds.width, y: round(pt.y) + 0.5))
        hLine.stroke()
    }

    private func drawCornerBrackets(for rect: CGRect, color: NSColor) {
        let len: CGFloat = min(10, min(rect.width, rect.height) * 0.25)
        let path = NSBezierPath()
        path.lineWidth = 2.4
        path.lineCapStyle = .square

        // Haut-gauche
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + len))
        path.line(to: CGPoint(x: rect.minX, y: rect.minY))
        path.line(to: CGPoint(x: rect.minX + len, y: rect.minY))

        // Haut-droite
        path.move(to: CGPoint(x: rect.maxX - len, y: rect.minY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY + len))

        // Bas-gauche
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - len))
        path.line(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.line(to: CGPoint(x: rect.minX + len, y: rect.maxY))

        // Bas-droite
        path.move(to: CGPoint(x: rect.maxX - len, y: rect.maxY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.maxY - len))

        color.setStroke()
        path.stroke()
    }

    private func drawDimensionsBadge(for rect: CGRect, isOCR: Bool) {
        let pxW = max(1, Int(round(rect.width * pixelScaleX)))
        let pxH = max(1, Int(round(rect.height * pixelScaleY)))
        let text = isOCR ? "OCR Texte · \(pxW) × \(pxH)" : "\(pxW) × \(pxH) px"

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attrStr.size()

        let padX: CGFloat = 9
        let padY: CGFloat = 4.5
        let badgeW = ceil(textSize.width) + padX * 2
        let badgeH = ceil(textSize.height) + padY * 2

        // Place la pastille juste sous le coin bas-droite du rectangle (ou au-dessus si proche du bas de l'écran)
        var bx = min(bounds.width - badgeW - 8, max(8, rect.maxX - badgeW))
        var by = rect.maxY + 8
        if by + badgeH > bounds.height - 10 {
            by = rect.minY - badgeH - 8
        }
        if by < 10 {
            bx = min(bounds.width - badgeW - 10, rect.minX + 8)
            by = rect.minY + 8
        }

        let pillRect = CGRect(x: round(bx), y: round(by), width: badgeW, height: badgeH)
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)

        let bgColor = isOCR
            ? warmAmber.withAlphaComponent(0.92)
            : NSColor(calibratedWhite: 0.10, alpha: 0.84)
        bgColor.setFill()
        pillPath.fill()

        NSColor.white.withAlphaComponent(0.18).setStroke()
        pillPath.lineWidth = 0.8
        pillPath.stroke()

        attrStr.draw(at: CGPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
    }

    private func drawTopHintBanner() {
        let isOCR = (effectiveMode == .ocrText)
        let hint = isOCR
            ? "Glisser pour capturer le texte (OCR) · Espace = Déplacer · Échap = Annuler"
            : "Glisser pour capturer et copier · Espace = Déplacer · ⌥ = Texte (OCR) · Échap = Annuler"

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.95)
        ]
        let attrStr = NSAttributedString(string: hint, attributes: attrs)
        let textSize = attrStr.size()

        let padX: CGFloat = 14
        let padY: CGFloat = 6.5
        let pillW = ceil(textSize.width) + padX * 2
        let pillH = ceil(textSize.height) + padY * 2
        let pillRect = CGRect(
            x: round((bounds.width - pillW) / 2),
            y: 44,
            width: pillW,
            height: pillH
        )

        let path = NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2)
        NSColor(calibratedWhite: 0.08, alpha: 0.80).setFill()
        path.fill()

        NSColor.white.withAlphaComponent(0.16).setStroke()
        path.lineWidth = 0.8
        path.stroke()

        attrStr.draw(at: CGPoint(x: pillRect.minX + padX, y: pillRect.minY + padY))
    }
}

// MARK: - Gestionnaire principal de Capture de zone à la volée

final class ScreenCaptureManager: ObservableObject {
    static let shared = ScreenCaptureManager()

    private static let hotKeyID: UInt32 = 300

    @Published private(set) var isScreenRecordingGranted: Bool = false
    @Published private(set) var isCapturing: Bool = false
    @Published var statusFeedback: String? = nil

    @Published var shortcutPreset: ScreenshotShortcutPreset {
        didSet {
            UserDefaults.standard.set(shortcutPreset.rawValue, forKey: "screenCapture.shortcutPreset")
            syncHotKey()
        }
    }

    @Published var shortcutEnabled: Bool {
        didSet {
            UserDefaults.standard.set(shortcutEnabled, forKey: "screenCapture.shortcutEnabled")
            syncHotKey()
        }
    }

    @Published var playSound: Bool {
        didSet {
            UserDefaults.standard.set(playSound, forKey: "screenCapture.playSound")
        }
    }

    private var isModuleEnabled: Bool = true
    private var activePanels: [(screen: NSScreen, panel: ScreenSelectionPanel, view: ScreenSelectionOverlayView, cgImage: CGImage)] = []
    private var localEventMonitor: Any?
    private var globalKeyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var feedbackWorkItem: DispatchWorkItem?
    private var cursorPushed: Bool = false

    private init() {
        let savedPreset = UserDefaults.standard.string(forKey: "screenCapture.shortcutPreset") ?? ScreenshotShortcutPreset.cmdShiftS.rawValue
        self.shortcutPreset = ScreenshotShortcutPreset(rawValue: savedPreset) ?? .cmdShiftS

        if UserDefaults.standard.object(forKey: "screenCapture.shortcutEnabled") != nil {
            self.shortcutEnabled = UserDefaults.standard.bool(forKey: "screenCapture.shortcutEnabled")
        } else {
            self.shortcutEnabled = true
        }

        if UserDefaults.standard.object(forKey: "screenCapture.playSound") != nil {
            self.playSound = UserDefaults.standard.bool(forKey: "screenCapture.playSound")
        } else {
            self.playSound = true
        }

        refreshPermissionStatus()
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        if !enabled && isCapturing {
            cancelInteractiveCapture()
        }
        syncHotKey()
    }

    func refreshPermissionStatus() {
        isScreenRecordingGranted = CGPreflightScreenCaptureAccess()
    }

    func requestScreenRecordingPermission() {
        let granted = CGRequestScreenCaptureAccess()
        isScreenRecordingGranted = granted
        if !granted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func syncHotKey() {
        HotKeyManager.shared.unregister(id: Self.hotKeyID)
        guard isModuleEnabled && shortcutEnabled else { return }

        HotKeyManager.shared.registerCustom(
            id: Self.hotKeyID,
            keyCode: shortcutPreset.keyCode,
            carbonModifiers: shortcutPreset.carbonModifiers
        ) { [weak self] in
            self?.startInteractiveCapture(mode: .image)
        }
    }

    // MARK: - Lancement de la capture plein écran figée

    func startInteractiveCapture(mode: ScreenCaptureMode = .image) {
        guard isModuleEnabled else { return }
        if isCapturing {
            cancelInteractiveCapture()
            return
        }

        refreshPermissionStatus()
        guard isScreenRecordingGranted else {
            CutToastHUDController.shared.show(
                message: "Autorise ClipMac dans Enregistrement de l'écran",
                symbolName: "rectangle.dashed.badge.record",
                duration: 2.8
            )
            requestScreenRecordingPermission()
            postFeedback("Autorise l'enregistrement d'écran")
            return
        }

        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        } else {
            previousApp = HubPanelController.shared.previousApp
        }

        let hadVisibleClipMacPanel = HubPanelController.shared.isVisible || PanelController.shared.isVisible
        if HubPanelController.shared.isVisible {
            HubPanelController.shared.hidePanel(restoreFocus: false)
        }
        if PanelController.shared.isVisible {
            PanelController.shared.hidePanel(restoreFocus: false)
        }

        isCapturing = true
        let captureDelay: TimeInterval = hadVisibleClipMacPanel ? 0.06 : 0.0

        DispatchQueue.main.asyncAfter(deadline: .now() + captureDelay) { [weak self] in
            self?.freezeScreensAndShowOverlay(mode: mode)
        }
    }

    private func freezeScreensAndShowOverlay(mode: ScreenCaptureMode) {
        let screensSnapshot = NSScreen.screens
        guard !screensSnapshot.isEmpty else {
            isCapturing = false
            return
        }

        let screenEntries: [(screen: NSScreen, frame: NSRect, scale: CGFloat, displayID: CGDirectDisplayID)] = screensSnapshot.compactMap { scr in
            guard let id = scr.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return nil
            }
            return (scr, scr.frame, scr.backingScaleFactor, id)
        }

        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                var captured: [(NSScreen, NSRect, CGImage)] = []

                for entry in screenEntries {
                    guard let scDisplay = content.displays.first(where: { $0.displayID == entry.displayID }) else {
                        continue
                    }
                    let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
                    let config = SCStreamConfiguration()
                    config.width = max(1, Int(round(entry.frame.width * entry.scale)))
                    config.height = max(1, Int(round(entry.frame.height * entry.scale)))
                    config.showsCursor = false
                    config.capturesAudio = false

                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    captured.append((entry.screen, entry.frame, image))
                }

                if captured.isEmpty {
                    self.isCapturing = false
                    self.refreshPermissionStatus()
                    self.postFeedback("Impossible de capturer l'écran")
                    return
                }
                self.presentOverlayPanels(captured: captured, mode: mode)
            } catch {
                self.isCapturing = false
                self.refreshPermissionStatus()
                CutToastHUDController.shared.show(
                    message: "Autorise l'Enregistrement de l'écran pour ClipMac",
                    symbolName: "rectangle.dashed.badge.record",
                    duration: 2.6
                )
                self.requestScreenRecordingPermission()
            }
        }
    }

    private func presentOverlayPanels(captured: [(NSScreen, NSRect, CGImage)], mode: ScreenCaptureMode) {
        let mouseLoc = NSEvent.mouseLocation
        var primaryPanelToFocus: ScreenSelectionPanel?

        for (index, (screen, frame, cgImage)) in captured.enumerated() {
            let panel = ScreenSelectionPanel(screenFrame: frame)
            let overlayView = ScreenSelectionOverlayView(frame: frame, cgImage: cgImage, mode: mode)

            overlayView.onMouseEnteredScreen = { [weak panel] in
                if let panel = panel, !panel.isKeyWindow {
                    panel.makeKeyAndOrderFront(nil)
                }
            }
            overlayView.onSelectionCancelled = { [weak self] in
                self?.cancelInteractiveCapture()
            }
            overlayView.onSelectionFinished = { [weak self] rect, chosenMode in
                self?.completeSelection(
                    screenFrame: frame,
                    frozenCGImage: cgImage,
                    selectionRect: rect,
                    mode: chosenMode
                )
            }

            panel.contentView = overlayView
            panel.orderFrontRegardless()
            activePanels.append((screen, panel, overlayView, cgImage))

            if NSMouseInRect(mouseLoc, frame, false) || (index == 0 && primaryPanelToFocus == nil) {
                primaryPanelToFocus = panel
            }
        }

        if !cursorPushed {
            NSCursor.crosshair.push()
            cursorPushed = true
        }

        NSApp.activate(ignoringOtherApps: true)
        if let targetPanel = primaryPanelToFocus {
            targetPanel.makeKeyAndOrderFront(nil)
            targetPanel.makeFirstResponder(targetPanel.contentView)
        }

        installOverlayEventMonitors()
    }

    private func installOverlayEventMonitors() {
        removeOverlayEventMonitors()

        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self = self, self.isCapturing else { return event }

            switch event.type {
            case .keyDown:
                if event.keyCode == 53 { // Échap
                    self.cancelInteractiveCapture()
                    return nil
                }
                if event.keyCode == 49 { // Barre d'espace (déplacer le rectangle en cours)
                    for item in self.activePanels {
                        item.view.isSpacePressed = true
                    }
                    return nil
                }
            case .keyUp:
                if event.keyCode == 49 {
                    for item in self.activePanels {
                        item.view.isSpacePressed = false
                    }
                    return nil
                }
            case .flagsChanged:
                for item in self.activePanels {
                    item.view.updateModifierFlags(event.modifierFlags)
                }
            default:
                break
            }
            return event
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.isCapturing else { return }
            if event.keyCode == 53 {
                DispatchQueue.main.async {
                    self.cancelInteractiveCapture()
                }
            }
        }
    }

    private func removeOverlayEventMonitors() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalKeyMonitor {
            NSEvent.removeMonitor(global)
            globalKeyMonitor = nil
        }
    }

    func cancelInteractiveCapture() {
        dismissOverlays(restoreFocus: true)
    }

    private func dismissOverlays(restoreFocus: Bool) {
        removeOverlayEventMonitors()

        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        NSCursor.arrow.set()

        for entry in activePanels {
            entry.panel.orderOut(nil)
        }
        activePanels.removeAll()
        isCapturing = false

        if restoreFocus, let prev = previousApp, !prev.isTerminated {
            prev.activate()
        }
    }

    // MARK: - Découpe Retina & Copie automatique dans le presse-papiers (Image ou OCR)

    private func completeSelection(
        screenFrame: NSRect,
        frozenCGImage: CGImage,
        selectionRect: CGRect,
        mode: ScreenCaptureMode
    ) {
        dismissOverlays(restoreFocus: true)

        let scaleX = screenFrame.width > 0 ? CGFloat(frozenCGImage.width) / screenFrame.width : 2.0
        let scaleY = screenFrame.height > 0 ? CGFloat(frozenCGImage.height) / screenFrame.height : 2.0

        let fullImageBounds = CGRect(x: 0, y: 0, width: frozenCGImage.width, height: frozenCGImage.height)
        let pixelRect = CGRect(
            x: round(selectionRect.minX * scaleX),
            y: round(selectionRect.minY * scaleY),
            width: max(1, round(selectionRect.width * scaleX)),
            height: max(1, round(selectionRect.height * scaleY))
        ).intersection(fullImageBounds)

        guard !pixelRect.isEmpty, let croppedCG = frozenCGImage.cropping(to: pixelRect) else {
            postFeedback("Zone invalide")
            return
        }

        if mode == .ocrText {
            performOCRAndCopy(on: croppedCG)
        } else {
            copyImageToClipboard(croppedCG: croppedCG, logicalSize: selectionRect.size)
        }
    }

    private func copyImageToClipboard(croppedCG: CGImage, logicalSize: CGSize) {
        let rep = NSBitmapImageRep(cgImage: croppedCG)
        rep.size = logicalSize // Préserve la densité Retina 2× lors du collage

        let pb = NSPasteboard.general
        pb.clearContents()

        let pbItem = NSPasteboardItem()
        var wroteAny = false

        if let pngData = rep.representation(using: .png, properties: [:]) {
            pbItem.setData(pngData, forType: .png)
            wroteAny = true
        }
        if let tiffData = rep.tiffRepresentation {
            pbItem.setData(tiffData, forType: .tiff)
            wroteAny = true
        }

        if wroteAny {
            pb.writeObjects([pbItem])
        } else {
            let fallbackImage = NSImage(cgImage: croppedCG, size: logicalSize)
            pb.writeObjects([fallbackImage])
        }

        if playSound {
            playShutterFeedbackSound()
        }

        let summary = "Capture copiée (\(croppedCG.width) × \(croppedCG.height) px)"
        postFeedback("Copiée (\(croppedCG.width)×\(croppedCG.height))")
        CutToastHUDController.shared.show(message: summary, symbolName: "viewfinder", duration: 1.5)
    }

    private func performOCRAndCopy(on cgImage: CGImage) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["fr-FR", "en-US"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])

            let lines: [String] = (request.results ?? []).compactMap { obs in
                obs.topCandidates(1).first?.string
            }
            let extracted = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async {
                guard let self = self else { return }
                if extracted.isEmpty {
                    self.postFeedback("Aucun texte détecté")
                    CutToastHUDController.shared.show(
                        message: "Aucun texte détecté dans la zone",
                        symbolName: "text.viewfinder",
                        duration: 1.6
                    )
                    return
                }

                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(extracted, forType: .string)

                if self.playSound {
                    NSSound(named: NSSound.Name("Tink"))?.play()
                }

                let label = lines.count <= 1
                    ? "Texte capturé copié"
                    : "Texte capturé copié (\(lines.count) lignes)"
                self.postFeedback("Texte copié")
                CutToastHUDController.shared.show(message: label, symbolName: "text.viewfinder", duration: 1.6)
            }
        }
    }

    private func playShutterFeedbackSound() {
        let systemShutterPath = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
        if FileManager.default.fileExists(atPath: systemShutterPath),
           let sound = NSSound(contentsOfFile: systemShutterPath, byReference: true) {
            sound.play()
        } else {
            NSSound(named: NSSound.Name("Tink"))?.play()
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
