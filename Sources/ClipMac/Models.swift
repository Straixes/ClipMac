import Foundation
import AppKit
import Carbon

enum ClipboardContentType: String, Codable {
    case text
    case image
    case files
}

struct PinFolder: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var emoji: String
}

struct ExcludedApp: Identifiable, Codable, Equatable {
    var id: String { bundleID.lowercased() }
    let bundleID: String
    var name: String
    var isEnabled: Bool

    static let defaultPasswordManagers: [ExcludedApp] = [
        ExcludedApp(bundleID: "com.apple.Passwords", name: "Mots de passe (Apple)", isEnabled: true),
        ExcludedApp(bundleID: "com.apple.keychainaccess", name: "Trousseau d'accès", isEnabled: true),
        ExcludedApp(bundleID: "com.1password.1password", name: "1Password", isEnabled: true),
        ExcludedApp(bundleID: "com.agilebits.onepassword7", name: "1Password 7", isEnabled: true),
        ExcludedApp(bundleID: "com.bitwarden.desktop", name: "Bitwarden", isEnabled: true),
        ExcludedApp(bundleID: "me.proton.pass.macos", name: "Proton Pass", isEnabled: true),
        ExcludedApp(bundleID: "org.keepassxc.keepassxc", name: "KeePassXC", isEnabled: true),
        ExcludedApp(bundleID: "com.dashlane.Dashlane", name: "Dashlane", isEnabled: true),
        ExcludedApp(bundleID: "com.dashlane.dashlanephonefinal", name: "Dashlane (App)", isEnabled: true),
        ExcludedApp(bundleID: "com.lastpass.LastPass", name: "LastPass", isEnabled: true),
        ExcludedApp(bundleID: "com.nordpass.macos", name: "NordPass", isEnabled: true),
        ExcludedApp(bundleID: "in.sinew.Enpass-Desktop", name: "Enpass", isEnabled: true)
    ]
}

enum FilterSelection: Equatable {
    case all
    case pinned
    case folder(UUID)
}

struct ClipboardItem: Identifiable, Codable, Equatable {
    let id: UUID
    let contentType: ClipboardContentType
    var textContent: String?
    var rtfFileName: String?
    var htmlFileName: String?
    var imageFileName: String?
    var thumbnailFileName: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var filePaths: [String]?
    var sourceAppName: String?
    var sourceAppBundleID: String?
    var createdAt: Date
    var isPinned: Bool
    var folderID: UUID?
    var customTitle: String?
    var contentSignature: String

    var hasRichFormatting: Bool {
        rtfFileName != nil || htmlFileName != nil
    }

    var displayTitle: String {
        switch contentType {
        case .text:
            let trimmed = (textContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? (textContent ?? "") : trimmed
        case .image:
            if let title = customTitle, !title.isEmpty { return title }
            if let w = imageWidth, let h = imageHeight {
                return "Image copiée (\(w) × \(h) px)"
            }
            return "Image copiée"
        case .files:
            guard let paths = filePaths, !paths.isEmpty else { return "Fichier copié" }
            if paths.count == 1 {
                return URL(fileURLWithPath: paths[0]).lastPathComponent
            }
            let first = URL(fileURLWithPath: paths[0]).lastPathComponent
            return "\(first) + \(paths.count - 1) autre(s)"
        }
    }

    var metadataSubtitle: String {
        var parts: [String] = []
        if let app = sourceAppName, !app.isEmpty {
            parts.append(app)
        }
        switch contentType {
        case .text:
            let count = (textContent ?? "").count
            let lines = (textContent ?? "").components(separatedBy: .newlines).count
            if lines > 1 {
                parts.append("\(lines) lignes • \(count) car.")
            } else {
                parts.append("\(count) car.")
            }
        case .image:
            if let w = imageWidth, let h = imageHeight {
                parts.append("\(w)×\(h)")
            }
        case .files:
            if let paths = filePaths {
                parts.append(paths.count == 1 ? "1 fichier" : "\(paths.count) fichiers")
            }
        }
        parts.append(Self.relativeTime(from: createdAt))
        return parts.joined(separator: " • ")
    }

    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }

        if let title = customTitle, title.lowercased().contains(q) {
            return true
        }
        if let text = textContent, text.lowercased().contains(q) {
            return true
        }
        if let paths = filePaths {
            for p in paths where p.lowercased().contains(q) {
                return true
            }
        }
        if let app = sourceAppName, app.lowercased().contains(q) {
            return true
        }
        if contentType == .image && ("image".contains(q) || "capture".contains(q) || "photo".contains(q)) {
            return true
        }
        return false
    }

    static func relativeTime(from date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 10 { return "À l'instant" }
        if seconds < 60 { return "Il y a \(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "Il y a \(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "Il y a \(hours) h" }
        let days = hours / 24
        if days == 1 { return "Hier" }
        return "Il y a \(days) j"
    }
}

enum ShortcutPreset: String, CaseIterable, Identifiable {
    case cmdShiftV = "cmdShiftV"
    case optV = "optV"
    case ctrlOptV = "ctrlOptV"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cmdShiftV: return "⌘ + ⇧ + V"
        case .optV: return "⌥ + V"
        case .ctrlOptV: return "⌃ + ⌥ + V"
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .cmdShiftV: return UInt32(cmdKey | shiftKey)
        case .optV: return UInt32(optionKey)
        case .ctrlOptV: return UInt32(controlKey | optionKey)
        }
    }

    var keyCode: UInt32 {
        return UInt32(kVK_ANSI_V)
    }
}

final class StorageManager {
    static let shared = StorageManager()

    let appSupportURL: URL
    let imagesDirectoryURL: URL
    let thumbnailsDirectoryURL: URL
    let richTextDirectoryURL: URL
    let historyFileURL: URL
    let foldersFileURL: URL
    let excludedAppsFileURL: URL

    private let thumbnailMemoryCache = NSCache<NSString, NSImage>()

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        appSupportURL = base.appendingPathComponent("ClipMac", isDirectory: true)
        imagesDirectoryURL = appSupportURL.appendingPathComponent("Images", isDirectory: true)
        thumbnailsDirectoryURL = appSupportURL.appendingPathComponent("Thumbnails", isDirectory: true)
        richTextDirectoryURL = appSupportURL.appendingPathComponent("RichText", isDirectory: true)

        historyFileURL = appSupportURL.appendingPathComponent("history.json", isDirectory: false)
        foldersFileURL = appSupportURL.appendingPathComponent("folders.json", isDirectory: false)
        excludedAppsFileURL = appSupportURL.appendingPathComponent("excluded_apps.json", isDirectory: false)

        thumbnailMemoryCache.countLimit = 80

        try? FileManager.default.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: thumbnailsDirectoryURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: richTextDirectoryURL, withIntermediateDirectories: true)
    }

    // MARK: - History, Folders & Excluded Apps JSON

    func loadHistory() -> [ClipboardItem] {
        guard let data = try? Data(contentsOf: historyFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ClipboardItem].self, from: data)) ?? []
    }

    func saveHistory(_ items: [ClipboardItem]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }

    func loadFolders() -> [PinFolder] {
        guard let data = try? Data(contentsOf: foldersFileURL) else { return [] }
        return (try? JSONDecoder().decode([PinFolder].self, from: data)) ?? []
    }

    func saveFolders(_ folders: [PinFolder]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(folders) {
            try? data.write(to: foldersFileURL, options: .atomic)
        }
    }

    func loadExcludedApps() -> [ExcludedApp] {
        guard let data = try? Data(contentsOf: excludedAppsFileURL),
              let saved = try? JSONDecoder().decode([ExcludedApp].self, from: data) else {
            return ExcludedApp.defaultPasswordManagers
        }
        return saved
    }

    func saveExcludedApps(_ apps: [ExcludedApp]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(apps) {
            try? data.write(to: excludedAppsFileURL, options: .atomic)
        }
    }

    // MARK: - Images & Lightweight Thumbnails

    func saveImageData(_ pngData: Data, fileName: String) -> Bool {
        let url = imagesDirectoryURL.appendingPathComponent(fileName)
        do {
            try pngData.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func generateAndSaveThumbnail(from sourceImage: NSImage, thumbFileName: String, maxDimension: CGFloat = 420) -> Bool {
        let origSize = sourceImage.size
        guard origSize.width > 0, origSize.height > 0 else { return false }

        let scale = min(1.0, maxDimension / max(origSize.width, origSize.height))
        let targetW = max(1, Int(round(origSize.width * scale)))
        let targetH = max(1, Int(round(origSize.height * scale)))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetW,
            pixelsHigh: targetH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return false
        }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            ctx.imageInterpolation = .high
            NSGraphicsContext.current = ctx
            sourceImage.draw(
                in: NSRect(x: 0, y: 0, width: CGFloat(targetW), height: CGFloat(targetH)),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.78]) else {
            return false
        }

        let url = thumbnailsDirectoryURL.appendingPathComponent(thumbFileName)
        do {
            try jpegData.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func loadThumbnailImage(item: ClipboardItem) -> NSImage? {
        if let thumbName = item.thumbnailFileName {
            if let cached = thumbnailMemoryCache.object(forKey: thumbName as NSString) {
                return cached
            }
            let url = thumbnailsDirectoryURL.appendingPathComponent(thumbName)
            if let img = NSImage(contentsOf: url) {
                thumbnailMemoryCache.setObject(img, forKey: thumbName as NSString)
                return img
            }
        }
        if let fullName = item.imageFileName {
            return loadNSImage(fileName: fullName)
        }
        return nil
    }

    func loadNSImage(fileName: String) -> NSImage? {
        let url = imagesDirectoryURL.appendingPathComponent(fileName)
        return NSImage(contentsOf: url)
    }

    // MARK: - Rich Text (RTF & HTML)

    func saveRichData(_ data: Data, fileName: String) -> Bool {
        let url = richTextDirectoryURL.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    func loadRichData(fileName: String?) -> Data? {
        guard let fileName = fileName else { return nil }
        let url = richTextDirectoryURL.appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    // MARK: - Deletion & Cleanup

    func deleteAssets(for item: ClipboardItem) {
        if let img = item.imageFileName {
            try? FileManager.default.removeItem(at: imagesDirectoryURL.appendingPathComponent(img))
        }
        if let thumb = item.thumbnailFileName {
            thumbnailMemoryCache.removeObject(forKey: thumb as NSString)
            try? FileManager.default.removeItem(at: thumbnailsDirectoryURL.appendingPathComponent(thumb))
        }
        if let rtf = item.rtfFileName {
            try? FileManager.default.removeItem(at: richTextDirectoryURL.appendingPathComponent(rtf))
        }
        if let html = item.htmlFileName {
            try? FileManager.default.removeItem(at: richTextDirectoryURL.appendingPathComponent(html))
        }
    }

    func cleanupOrphanAssets(validItems: [ClipboardItem]) {
        let validImages = Set(validItems.compactMap { $0.imageFileName })
        if let files = try? FileManager.default.contentsOfDirectory(atPath: imagesDirectoryURL.path) {
            for f in files where !validImages.contains(f) {
                try? FileManager.default.removeItem(at: imagesDirectoryURL.appendingPathComponent(f))
            }
        }

        let validThumbs = Set(validItems.compactMap { $0.thumbnailFileName })
        if let files = try? FileManager.default.contentsOfDirectory(atPath: thumbnailsDirectoryURL.path) {
            for f in files where !validThumbs.contains(f) {
                try? FileManager.default.removeItem(at: thumbnailsDirectoryURL.appendingPathComponent(f))
            }
        }

        let validRich = Set(validItems.compactMap { $0.rtfFileName } + validItems.compactMap { $0.htmlFileName })
        if let files = try? FileManager.default.contentsOfDirectory(atPath: richTextDirectoryURL.path) {
            for f in files where !validRich.contains(f) {
                try? FileManager.default.removeItem(at: richTextDirectoryURL.appendingPathComponent(f))
            }
        }
    }
}
