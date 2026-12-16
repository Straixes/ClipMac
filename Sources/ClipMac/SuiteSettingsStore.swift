import Foundation
import Combine

/// Gère l'activation modulaire de chaque outil et l'épinglage optionnel du Hub
final class SuiteSettingsStore: ObservableObject {
    static let shared = SuiteSettingsStore()

    @Published var showModuleSettings: Bool = false
    @Published var isHubPinned: Bool = false

    @Published var clipboardEnabled: Bool {
        didSet {
            UserDefaults.standard.set(clipboardEnabled, forKey: "module.clipboard")
            applyClipboardModuleState()
        }
    }

    @Published var systemMonitorEnabled: Bool {
        didSet {
            UserDefaults.standard.set(systemMonitorEnabled, forKey: "module.systemMonitor")
            SystemMonitorManager.shared.setModuleEnabled(systemMonitorEnabled)
        }
    }

    @Published var keepAwakeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(keepAwakeEnabled, forKey: "module.keepAwake")
            if !keepAwakeEnabled && KeepAwakeManager.shared.isActive {
                KeepAwakeManager.shared.deactivate()
            }
        }
    }

    @Published var windowSnapEnabled: Bool {
        didSet {
            UserDefaults.standard.set(windowSnapEnabled, forKey: "module.windowSnap")
            WindowSnapManager.shared.setModuleEnabled(windowSnapEnabled)
        }
    }

    @Published var finderCutEnabled: Bool {
        didSet {
            UserDefaults.standard.set(finderCutEnabled, forKey: "module.finderCut")
            FinderCutManager.shared.setModuleEnabled(finderCutEnabled)
        }
    }

    @Published var finderDeleteToTrashEnabled: Bool {
        didSet {
            UserDefaults.standard.set(finderDeleteToTrashEnabled, forKey: "module.finderDeleteToTrash")
            FinderCutManager.shared.setDeleteToTrashEnabled(finderDeleteToTrashEnabled)
        }
    }

    @Published var screenCaptureEnabled: Bool {
        didSet {
            UserDefaults.standard.set(screenCaptureEnabled, forKey: "module.screenCapture")
            ScreenCaptureManager.shared.setModuleEnabled(screenCaptureEnabled)
        }
    }

    @Published var ambientSoundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(ambientSoundEnabled, forKey: "module.ambientSound")
            AmbientSoundManager.shared.setModuleEnabled(ambientSoundEnabled)
        }
    }

    @Published var speedTestEnabled: Bool {
        didSet {
            UserDefaults.standard.set(speedTestEnabled, forKey: "module.speedTest")
            SpeedTestManager.shared.setModuleEnabled(speedTestEnabled)
        }
    }

    @Published var imageConverterEnabled: Bool {
        didSet {
            UserDefaults.standard.set(imageConverterEnabled, forKey: "module.imageConverter")
        }
    }

    private init() {
        self.clipboardEnabled = Self.readBool(key: "module.clipboard", defaultValue: true)
        self.systemMonitorEnabled = Self.readBool(key: "module.systemMonitor", defaultValue: true)
        self.keepAwakeEnabled = Self.readBool(key: "module.keepAwake", defaultValue: true)
        self.windowSnapEnabled = Self.readBool(key: "module.windowSnap", defaultValue: true)
        self.finderCutEnabled = Self.readBool(key: "module.finderCut", defaultValue: true)
        self.finderDeleteToTrashEnabled = Self.readBool(key: "module.finderDeleteToTrash", defaultValue: true)
        self.screenCaptureEnabled = Self.readBool(key: "module.screenCapture", defaultValue: true)
        self.ambientSoundEnabled = Self.readBool(key: "module.ambientSound", defaultValue: true)
        self.speedTestEnabled = Self.readBool(key: "module.speedTest", defaultValue: true)
        self.imageConverterEnabled = Self.readBool(key: "module.imageConverter", defaultValue: true)
    }

    func applyAllModuleStatesOnLaunch() {
        applyClipboardModuleState()
        SystemMonitorManager.shared.setModuleEnabled(systemMonitorEnabled)
        WindowSnapManager.shared.setModuleEnabled(windowSnapEnabled)
        FinderCutManager.shared.setModuleEnabled(finderCutEnabled)
        FinderCutManager.shared.setDeleteToTrashEnabled(finderDeleteToTrashEnabled)
        ScreenCaptureManager.shared.setModuleEnabled(screenCaptureEnabled)
        AmbientSoundManager.shared.setModuleEnabled(ambientSoundEnabled)
        SpeedTestManager.shared.setModuleEnabled(speedTestEnabled)
    }

    private func applyClipboardModuleState() {
        let store = ClipboardStore.shared
        if clipboardEnabled {
            store.isMonitoringPaused = false
            store.startMonitoring()
            HotKeyManager.shared.register(preset: store.shortcutPreset)
        } else {
            store.stopMonitoring()
            HotKeyManager.shared.unregister()
        }
    }

    private static func readBool(key: String, defaultValue: Bool) -> Bool {
        if UserDefaults.standard.object(forKey: key) != nil {
            return UserDefaults.standard.bool(forKey: key)
        }
        return defaultValue
    }
}
