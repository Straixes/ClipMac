import Foundation
import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

enum ImageOutputFormat: String, CaseIterable, Identifiable {
    case jpeg = "jpg"
    case png = "png"
    case heic = "heic"
    case webp = "webp"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .webp: return "WebP"
        }
    }

    var utiIdentifier: String {
        switch self {
        case .jpeg: return UTType.jpeg.identifier
        case .png: return UTType.png.identifier
        case .heic: return UTType.heic.identifier
        case .webp: return UTType.webP.identifier
        }
    }

    var supportsQualitySlider: Bool {
        switch self {
        case .jpeg, .heic, .webp: return true
        case .png: return false
        }
    }

    static var supportedFormats: [ImageOutputFormat] {
        let supportedUTIs = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let set = Set(supportedUTIs)
        return Self.allCases.filter { set.contains($0.utiIdentifier) }
    }
}

enum ImageResizeOption: String, CaseIterable, Identifiable {
    case original = "original"
    case max2560 = "max2560"
    case max1920 = "max1920"
    case max1280 = "max1280"
    case half = "half"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .original: return "Taille d'origine"
        case .max2560: return "Max 2560 px"
        case .max1920: return "Max 1920 px"
        case .max1280: return "Max 1280 px"
        case .half: return "50 % (÷2)"
        }
    }
}

struct ImageConversionResult: Equatable {
    let outputURLs: [URL]
    let totalBeforeBytes: Int64
    let totalAfterBytes: Int64

    var summaryTitle: String {
        if outputURLs.count == 1 {
            return outputURLs[0].lastPathComponent
        }
        return "\(outputURLs.count) images converties"
    }

    var savingsBadge: String {
        let beforeStr = Self.formatBytes(totalBeforeBytes)
        let afterStr = Self.formatBytes(totalAfterBytes)
        guard totalBeforeBytes > 0 else { return afterStr }
        let ratio = (Double(totalAfterBytes) - Double(totalBeforeBytes)) / Double(totalBeforeBytes) * 100.0
        let pct = Int(round(ratio))
        if pct <= 0 {
            return "\(beforeStr) → \(afterStr) (\(pct)%)"
        } else {
            return "\(beforeStr) → \(afterStr) (+\(pct)%)"
        }
    }

    var savedBytes: Bool {
        totalAfterBytes <= totalBeforeBytes
    }

    static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 {
            return "\(bytes) o"
        }
        let kb = Double(bytes) / 1024.0
        if kb < 1024 {
            return String(format: "%.0f Ko", kb)
        }
        let mb = kb / 1024.0
        return String(format: "%.2f Mo", mb)
    }
}

final class ImageConverterManager: ObservableObject {
    static let shared = ImageConverterManager()

    @Published var outputFormat: ImageOutputFormat {
        didSet { UserDefaults.standard.set(outputFormat.rawValue, forKey: "imgConv.format") }
    }

    @Published var quality: Double {
        didSet { UserDefaults.standard.set(quality, forKey: "imgConv.quality") }
    }

    @Published var resizeOption: ImageResizeOption {
        didSet { UserDefaults.standard.set(resizeOption.rawValue, forKey: "imgConv.resize") }
    }

    @Published var stripMetadata: Bool {
        didSet { UserDefaults.standard.set(stripMetadata, forKey: "imgConv.stripMetadata") }
    }

    @Published var isDropTargeted: Bool = false
    @Published private(set) var isProcessing: Bool = false
    @Published var isFilePickerOpen: Bool = false
    @Published var lastResult: ImageConversionResult? = nil
    @Published var errorMessage: String? = nil

    let availableFormats: [ImageOutputFormat]

    private init() {
        let supported = ImageOutputFormat.supportedFormats
        self.availableFormats = supported.isEmpty ? [.jpeg, .png] : supported

        let savedFmt = UserDefaults.standard.string(forKey: "imgConv.format") ?? ImageOutputFormat.jpeg.rawValue
        let parsedFmt = ImageOutputFormat(rawValue: savedFmt) ?? .jpeg
        self.outputFormat = supported.contains(parsedFmt) ? parsedFmt : .jpeg

        let savedQuality = UserDefaults.standard.double(forKey: "imgConv.quality")
        self.quality = (savedQuality >= 0.2 && savedQuality <= 1.0) ? savedQuality : 0.82

        let savedResize = UserDefaults.standard.string(forKey: "imgConv.resize") ?? ImageResizeOption.original.rawValue
        self.resizeOption = ImageResizeOption(rawValue: savedResize) ?? .original

        if UserDefaults.standard.object(forKey: "imgConv.stripMetadata") != nil {
            self.stripMetadata = UserDefaults.standard.bool(forKey: "imgConv.stripMetadata")
        } else {
            self.stripMetadata = true
        }
    }

    // MARK: - Sélecteur de fichiers & Presse-papiers

    func pickAndConvertFiles() {
        isFilePickerOpen = true
        let panel = NSOpenPanel()
        panel.title = "Choisir une ou plusieurs images à convertir / compresser"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]

        let response = panel.runModal()
        isFilePickerOpen = false

        if response == .OK, !panel.urls.isEmpty {
            processURLs(panel.urls)
        }
    }

    func convertFromClipboard() {
        let pb = NSPasteboard.general
        // Si ce sont des fichiers images copiés dans le Finder
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let imageURLs = urls.filter { Self.isSupportedImageFile($0) }
            if !imageURLs.isEmpty {
                processURLs(imageURLs)
                return
            }
        }

        // Sinon, image brute en mémoire (ex: capture d'écran ⌘⌃⇧4)
        guard let img = NSImage(pasteboard: pb),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            errorMessage = "Aucune image trouvée dans le presse-papiers"
            return
        }

        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let stamp = Int(Date().timeIntervalSince1970)
        let tempSource = FileManager.default.temporaryDirectory.appendingPathComponent("Capture_\(stamp).png")

        do {
            try pngData.write(to: tempSource, options: .atomic)
            processURLs([tempSource], outputDirectoryOverride: downloads, deleteSourceAfter: true)
        } catch {
            errorMessage = "Impossible de lire l'image du presse-papiers"
        }
    }

    // MARK: - Traitement natif ImageIO (0 Mo retenu après exécution)

    func processURLs(_ urls: [URL], outputDirectoryOverride: URL? = nil, deleteSourceAfter: Bool = false) {
        let validURLs = urls.filter { Self.isSupportedImageFile($0) }
        guard !validURLs.isEmpty else {
            errorMessage = "Dépose un fichier image (PNG, JPG, HEIC, WebP, TIFF…)"
            return
        }

        isProcessing = true
        errorMessage = nil

        let fmt = outputFormat
        let qual = quality
        let resize = resizeOption
        let strip = stripMetadata

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var outputs: [URL] = []
            var beforeTotal: Int64 = 0
            var afterTotal: Int64 = 0

            for url in validURLs {
                autoreleasepool {
                    let srcSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
                    if let outURL = Self.convertSingleImage(
                        sourceURL: url,
                        outputDirOverride: outputDirectoryOverride,
                        format: fmt,
                        quality: qual,
                        resize: resize,
                        stripMetadata: strip
                    ) {
                        let dstSize = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
                        beforeTotal += srcSize
                        afterTotal += dstSize
                        outputs.append(outURL)
                    }
                    if deleteSourceAfter {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
            }

            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isProcessing = false
                if outputs.isEmpty {
                    self.errorMessage = "Échec de la conversion de l'image"
                } else {
                    self.lastResult = ImageConversionResult(
                        outputURLs: outputs,
                        totalBeforeBytes: beforeTotal,
                        totalAfterBytes: afterTotal
                    )
                }
            }
        }
    }

    func revealLastResultInFinder() {
        guard let urls = lastResult?.outputURLs, !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyLastResultToClipboard() {
        guard let urls = lastResult?.outputURLs, !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        if urls.count == 1, let image = NSImage(contentsOf: urls[0]) {
            pb.writeObjects([urls[0] as NSURL, image])
        } else {
            pb.writeObjects(urls.map { $0 as NSURL })
        }
    }

    static func isSupportedImageFile(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else {
            return false
        }
        return type.conforms(to: .image)
    }

    private static func convertSingleImage(
        sourceURL: URL,
        outputDirOverride: URL?,
        format: ImageOutputFormat,
        quality: Double,
        resize: ImageResizeOption,
        stripMetadata: Bool
    ) -> URL? {
        let srcOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, srcOptions) else {
            return nil
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let origW = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let origH = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let origMax = max(origW, origH)

        let targetMaxPixel: Int? = {
            guard origMax > 0 else { return nil }
            switch resize {
            case .original:
                return nil
            case .max2560:
                return origMax > 2560 ? 2560 : nil
            case .max1920:
                return origMax > 1920 ? 1920 : nil
            case .max1280:
                return origMax > 1280 ? 1280 : nil
            case .half:
                return max(1, origMax / 2)
            }
        }()

        // Génère le CGImage avec rotation EXIF déjà appliquée aux pixels
        var thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let maxPx = targetMaxPixel {
            thumbOpts[kCGImageSourceThumbnailMaxPixelSize] = maxPx
        } else if origMax > 0 {
            thumbOpts[kCGImageSourceThumbnailMaxPixelSize] = origMax
        }

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return nil
        }

        let destURL = uniqueDestinationURL(
            for: sourceURL,
            outputDirOverride: outputDirOverride,
            ext: format.rawValue
        )

        guard let dest = CGImageDestinationCreateWithURL(
            destURL as CFURL,
            format.utiIdentifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        var destProps: [CFString: Any] = [:]
        if !stripMetadata {
            for (k, v) in props {
                destProps[k] = v
            }
            // Les pixels ont déjà été orientés par kCGImageSourceCreateThumbnailWithTransform
            destProps[kCGImagePropertyOrientation] = 1
        }
        if format.supportsQualitySlider {
            destProps[kCGImageDestinationLossyCompressionQuality] = quality
        }

        // Sur JPEG sans canal alpha, fond blanc propre si l'image source avait de la transparence
        let imageToSave: CGImage
        if format == .jpeg, cgImage.alphaInfo != .none && cgImage.alphaInfo != .noneSkipLast && cgImage.alphaInfo != .noneSkipFirst {
            imageToSave = flattenOntoWhite(cgImage) ?? cgImage
        } else {
            imageToSave = cgImage
        }

        CGImageDestinationAddImage(dest, imageToSave, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: destURL)
            return nil
        }
        return destURL
    }

    private static func flattenOntoWhite(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    private static func uniqueDestinationURL(for sourceURL: URL, outputDirOverride: URL?, ext: String) -> URL {
        let dir = outputDirOverride ?? sourceURL.deletingLastPathComponent()
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let suffixBase = baseName.hasSuffix("_opt") ? baseName : "\(baseName)_opt"

        var candidate = dir.appendingPathComponent("\(suffixBase).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(suffixBase)_\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }
}
