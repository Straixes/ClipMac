import Foundation

final class LaunchAgentManager {
    static let shared = LaunchAgentManager()

    let label = "com.langq.clipmac"
    let plistURL: URL
    let installedAppExecutablePath: String

    private init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        plistURL = home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("com.langq.clipmac.plist", isDirectory: false)
        installedAppExecutablePath = home
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("ClipMac.app/Contents/MacOS/ClipMac", isDirectory: false)
            .path
    }

    var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    func resolvedExecutablePath() -> String {
        if FileManager.default.isExecutableFile(atPath: installedAppExecutablePath) {
            return installedAppExecutablePath
        }
        return Bundle.main.executablePath ?? installedAppExecutablePath
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            let launchAgentsDir = plistURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)

            let execPath = resolvedExecutablePath()
            let plistDict: [String: Any] = [
                "Label": label,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": [
                    "SuccessfulExit": false
                ],
                "ProcessType": "Interactive",
                "LimitLoadToSessionType": "Aqua"
            ]

            if let data = try? PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }
}
