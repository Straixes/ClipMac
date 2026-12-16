import Foundation
import AppKit
import Carbon
import Combine
import ApplicationServices

enum SnapPosition: String, CaseIterable, Identifiable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case maximize
    case center
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case leftThird
    case centerThird
    case rightThird
    case restore

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return "Moitié gauche"
        case .rightHalf: return "Moitié droite"
        case .topHalf: return "Moitié haute"
        case .bottomHalf: return "Moitié basse"
        case .maximize: return "Maximiser"
        case .center: return "Centrer"
        case .topLeft: return "Quart haut-gauche"
        case .topRight: return "Quart haut-droite"
        case .bottomLeft: return "Quart bas-gauche"
        case .bottomRight: return "Quart bas-droite"
        case .leftThird: return "Tiers gauche"
        case .centerThird: return "Tiers central"
        case .rightThird: return "Tiers droite"
        case .restore: return "Restaurer"
        }
    }

    var shortcutBadge: String? {
        switch self {
        case .leftHalf: return "⌃⌥←"
        case .rightHalf: return "⌃⌥→"
        case .topHalf: return "⌃⌥↑"
        case .bottomHalf: return "⌃⌥↓"
        case .maximize: return "⌃⌥↩"
        case .center: return "⌃⌥C"
        case .topLeft: return "⌃⌥U"
        case .topRight: return "⌃⌥I"
        case .bottomLeft: return "⌃⌥J"
        case .bottomRight: return "⌃⌥K"
        case .restore: return "⌃⌥⌫"
        default: return nil
        }
    }

    var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.inset.filled"
        case .rightHalf: return "rectangle.righthalf.inset.filled"
        case .topHalf: return "rectangle.tophalf.inset.filled"
        case .bottomHalf: return "rectangle.bottomhalf.inset.filled"
        case .maximize: return "arrow.up.left.and.arrow.down.right.rectangle.fill"
        case .center: return "rectangle.center.inset.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .leftThird: return "rectangle.split.3x1"
        case .centerThird: return "rectangle.split.3x1.fill"
        case .rightThird: return "rectangle.split.3x1"
        case .restore: return "arrow.uturn.backward.square"
        }
    }
}

final class WindowSnapManager: ObservableObject {
    static let shared = WindowSnapManager()

    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published var statusFeedback: String? = nil

    @Published var shortcutsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(shortcutsEnabled, forKey: "windowSnap.shortcutsEnabled")
            syncHotKeys()
        }
    }

    /// Marge autour des fenêtres placées (0, 6 ou 12 px)
    @Published var windowGap: Int {
        didSet {
            UserDefaults.standard.set(windowGap, forKey: "windowSnap.windowGap")
        }
    }

    private var isModuleEnabled: Bool = true
    private let hotKeyIDRange: ClosedRange<UInt32> = 100...115
    private var savedFramesByPID: [pid_t: CGRect] = [:]
    private var feedbackWorkItem: DispatchWorkItem?

    private init() {
        if UserDefaults.standard.object(forKey: "windowSnap.shortcutsEnabled") != nil {
            self.shortcutsEnabled = UserDefaults.standard.bool(forKey: "windowSnap.shortcutsEnabled")
        } else {
            self.shortcutsEnabled = true
        }
        self.windowGap = UserDefaults.standard.integer(forKey: "windowSnap.windowGap")
        refreshPermissionStatus()
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        syncHotKeys()
    }

    func refreshPermissionStatus() {
        isAccessibilityGranted = AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        isAccessibilityGranted = trusted

        if !trusted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func syncHotKeys() {
        HotKeyManager.shared.unregisterRange(hotKeyIDRange)
        guard isModuleEnabled && shortcutsEnabled else { return }

        let mods = UInt32(controlKey | optionKey)

        let bindings: [(UInt32, Int, SnapPosition)] = [
            (100, kVK_LeftArrow, .leftHalf),
            (101, kVK_RightArrow, .rightHalf),
            (102, kVK_UpArrow, .topHalf),
            (103, kVK_DownArrow, .bottomHalf),
            (104, kVK_Return, .maximize),
            (105, kVK_ANSI_C, .center),
            (106, kVK_ANSI_U, .topLeft),
            (107, kVK_ANSI_I, .topRight),
            (108, kVK_ANSI_J, .bottomLeft),
            (109, kVK_ANSI_K, .bottomRight),
            (110, kVK_Delete, .restore)
        ]

        for (id, keyCode, pos) in bindings {
            HotKeyManager.shared.registerCustom(
                id: id,
                keyCode: UInt32(keyCode),
                carbonModifiers: mods
            ) { [weak self] in
                self?.snap(pos, preferredApp: nil)
            }
        }
    }

    /// Place la fenêtre active (ou l'app précédente quand déclenché depuis un bouton du Hub)
    func snap(_ position: SnapPosition, preferredApp: NSRunningApplication?) {
        refreshPermissionStatus()
        guard isAccessibilityGranted else {
            requestAccessibilityPermission()
            postFeedback("Autorise l'Accessibilité dans Réglages Système")
            return
        }

        let targetApp: NSRunningApplication? = {
            if let pref = preferredApp, !pref.isTerminated, pref.bundleIdentifier != Bundle.main.bundleIdentifier {
                return pref
            }
            let front = NSWorkspace.shared.frontmostApplication
            if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
                return front
            }
            return nil
        }()

        guard let app = targetApp else {
            postFeedback("Aucune fenêtre cible active")
            return
        }

        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)

        var windowRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowRef)
        guard err == .success, let rawWin = windowRef else {
            postFeedback("Aucune fenêtre redimensionnable pour \(app.localizedName ?? "cette app")")
            return
        }
        let windowElement = rawWin as! AXUIElement

        // Lecture du cadre actuel (coordonnées Quartz : origine en haut à gauche de l'écran principal)
        let currentQuartzRect = readWindowQuartzRect(windowElement)

        if position == .restore {
            if let prev = savedFramesByPID[pid] {
                applyQuartzRect(prev, to: windowElement)
                postFeedback("Fenêtre restaurée")
            } else {
                postFeedback("Aucune position précédente mémorisée")
            }
            return
        }

        // Sauvegarde de la position avant le 1er placement ou si on veut pouvoir annuler
        if let cur = currentQuartzRect {
            savedFramesByPID[pid] = cur
        }

        let targetScreen = screenContaining(quartzRect: currentQuartzRect) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        let targetQuartzRect = computeTargetQuartzRect(for: position, on: screen, gap: CGFloat(windowGap))
        applyQuartzRect(targetQuartzRect, to: windowElement)
        postFeedback("\(app.localizedName ?? "Fenêtre") → \(position.title)")
    }

    // MARK: - Calculs géométriques multi-écrans (Cocoa <-> Quartz)

    private var primaryScreenHeight: CGFloat {
        // NSScreen.screens.first correspond toujours à l'écran principal (0,0) dans Quartz
        NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
    }

    private func cocoaToQuartz(_ cocoaRect: NSRect) -> CGRect {
        let qY = primaryScreenHeight - cocoaRect.maxY
        return CGRect(x: cocoaRect.origin.x, y: qY, width: cocoaRect.width, height: cocoaRect.height)
    }

    private func screenContaining(quartzRect: CGRect?) -> NSScreen? {
        guard let q = quartzRect else {
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        }
        let centerQ = CGPoint(x: q.midX, y: q.midY)
        let centerCocoa = NSPoint(x: centerQ.x, y: primaryScreenHeight - centerQ.y)

        if let match = NSScreen.screens.first(where: { $0.frame.contains(centerCocoa) }) {
            return match
        }
        return NSScreen.main
    }

    private func computeTargetQuartzRect(for position: SnapPosition, on screen: NSScreen, gap: CGFloat) -> CGRect {
        let vis = screen.visibleFrame
        let outer = vis.insetBy(dx: gap, dy: gap)
        let halfGap = gap / 2.0

        let cocoaTarget: NSRect
        switch position {
        case .leftHalf:
            cocoaTarget = NSRect(
                x: outer.minX,
                y: outer.minY,
                width: (outer.width / 2.0) - halfGap,
                height: outer.height
            )
        case .rightHalf:
            cocoaTarget = NSRect(
                x: outer.midX + halfGap,
                y: outer.minY,
                width: (outer.width / 2.0) - halfGap,
                height: outer.height
            )
        case .topHalf:
            cocoaTarget = NSRect(
                x: outer.minX,
                y: outer.midY + halfGap,
                width: outer.width,
                height: (outer.height / 2.0) - halfGap
            )
        case .bottomHalf:
            cocoaTarget = NSRect(
                x: outer.minX,
                y: outer.minY,
                width: outer.width,
                height: (outer.height / 2.0) - halfGap
            )
        case .maximize, .restore:
            cocoaTarget = outer
        case .center:
            let w = round(outer.width * 0.72)
            let h = round(outer.height * 0.80)
            cocoaTarget = NSRect(
                x: round(outer.midX - w / 2.0),
                y: round(outer.midY - h / 2.0),
                width: w,
                height: h
            )
        case .topLeft:
            cocoaTarget = NSRect(
                x: outer.minX,
                y: outer.midY + halfGap,
                width: (outer.width / 2.0) - halfGap,
                height: (outer.height / 2.0) - halfGap
            )
        case .topRight:
            cocoaTarget = NSRect(
                x: outer.midX + halfGap,
                y: outer.midY + halfGap,
                width: (outer.width / 2.0) - halfGap,
                height: (outer.height / 2.0) - halfGap
            )
        case .bottomLeft:
            cocoaTarget = NSRect(
                x: outer.minX,
                y: outer.minY,
                width: (outer.width / 2.0) - halfGap,
                height: (outer.height / 2.0) - halfGap
            )
        case .bottomRight:
            cocoaTarget = NSRect(
                x: outer.midX + halfGap,
                y: outer.minY,
                width: (outer.width / 2.0) - halfGap,
                height: (outer.height / 2.0) - halfGap
            )
        case .leftThird:
            let thirdW = (outer.width - (gap * 2.0)) / 3.0
            cocoaTarget = NSRect(x: outer.minX, y: outer.minY, width: thirdW, height: outer.height)
        case .centerThird:
            let thirdW = (outer.width - (gap * 2.0)) / 3.0
            cocoaTarget = NSRect(x: outer.minX + thirdW + gap, y: outer.minY, width: thirdW, height: outer.height)
        case .rightThird:
            let thirdW = (outer.width - (gap * 2.0)) / 3.0
            cocoaTarget = NSRect(x: outer.minX + (thirdW + gap) * 2.0, y: outer.minY, width: thirdW, height: outer.height)
        }

        return cocoaToQuartz(cocoaTarget)
    }

    private func readWindowQuartzRect(_ window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pVal = posRef, let sVal = sizeRef else {
            return nil
        }

        var pt = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(pVal as! AXValue, .cgPoint, &pt)
        AXValueGetValue(sVal as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }

    private func applyQuartzRect(_ rect: CGRect, to window: AXUIElement) {
        var pt = CGPoint(x: round(rect.origin.x), y: round(rect.origin.y))
        var sz = CGSize(width: round(rect.width), height: round(rect.height))

        // Astuce macOS multi-écrans : taille -> position -> taille garantit que macOS ne bloque pas la taille sur l'ancien écran
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &pt) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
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
}
