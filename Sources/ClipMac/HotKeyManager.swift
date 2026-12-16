import Foundation
import Carbon

final class HotKeyManager {
    static let shared = HotKeyManager()

    /// Raccourci principal du Presse-papiers (ID = 1)
    var onHotKeyPressed: (() -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]

    private let signature: OSType = OSType(0x434C4D43) // 'CLMC'

    private init() {
        installHandlerIfNeeded()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr {
                let id = hotKeyID.id
                DispatchQueue.main.async {
                    HotKeyManager.shared.dispatchHotKey(id: id)
                }
                return noErr
            }
            return OSStatus(eventNotHandledErr)
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
    }

    private func dispatchHotKey(id: UInt32) {
        if id == 1 {
            onHotKeyPressed?()
            return
        }
        handlers[id]?()
    }

    // MARK: - Presse-papiers (ID = 1)

    func register(preset: ShortcutPreset) {
        unregister(id: 1)
        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: signature, id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            preset.keyCode,
            preset.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let validRef = ref {
            hotKeyRefs[1] = validRef
        }
    }

    func unregister() {
        unregister(id: 1)
    }

    // MARK: - Raccourcis additionnels (Window Snapping, etc.)

    func registerCustom(id: UInt32, keyCode: UInt32, carbonModifiers: UInt32, action: @escaping () -> Void) {
        unregister(id: id)
        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let validRef = ref {
            hotKeyRefs[id] = validRef
            handlers[id] = action
        }
    }

    func unregister(id: UInt32) {
        if let ref = hotKeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
        handlers.removeValue(forKey: id)
    }

    func unregisterRange(_ ids: ClosedRange<UInt32>) {
        for id in ids {
            unregister(id: id)
        }
    }
}
