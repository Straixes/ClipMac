import AppKit

let bundleID = "com.langq.clipmac"
let currentPID = ProcessInfo.processInfo.processIdentifier

let runningInstances = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != currentPID }

if !runningInstances.isEmpty {
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("com.langq.clipmac.showPanel"),
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
