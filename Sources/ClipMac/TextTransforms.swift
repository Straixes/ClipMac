import Foundation
import SwiftUI

struct DetectedColorInfo {
    let color: Color
    let hexString: String
    let rgbString: String
}

enum TextTransforms {
    static func extractFirstURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("\n"),
           let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https" || scheme == "mailto") {
            return url
        }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url
    }

    static func cleanWhitespace(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines).map { line in
            line.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        var result: [String] = []
        var previousBlank = false
        for line in lines {
            if line.isEmpty {
                if !previousBlank {
                    result.append("")
                }
                previousBlank = true
            } else {
                result.append(line)
                previousBlank = false
            }
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func prettyPrintJSON(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
              (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func minifyJSON(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
              (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let compact = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: compact, encoding: .utf8) else {
            return nil
        }
        return str
    }

    static func parseColor(_ raw: String) -> DetectedColorInfo? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Hex format: #RGB or #RRGGBB
        if trimmed.hasPrefix("#") && (trimmed.count == 4 || trimmed.count == 7) {
            let hexPart = String(trimmed.dropFirst())
            let expanded = hexPart.count == 3
                ? hexPart.map { "\($0)\($0)" }.joined()
                : hexPart
            if let val = UInt64(expanded, radix: 16) {
                let r = Int((val >> 16) & 0xFF)
                let g = Int((val >> 8) & 0xFF)
                let b = Int(val & 0xFF)
                return DetectedColorInfo(
                    color: Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0),
                    hexString: String(format: "#%02X%02X%02X", r, g, b),
                    rgbString: "rgb(\(r), \(g), \(b))"
                )
            }
        }

        // 2. rgb(r, g, b) format
        let lower = trimmed.lowercased()
        if lower.hasPrefix("rgb(") && lower.hasSuffix(")") {
            let inner = String(lower.dropFirst(4).dropLast())
            let parts = inner.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 3, parts.allSatisfy({ (0...255).contains($0) }) {
                let (r, g, b) = (parts[0], parts[1], parts[2])
                return DetectedColorInfo(
                    color: Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0),
                    hexString: String(format: "#%02X%02X%02X", r, g, b),
                    rgbString: "rgb(\(r), \(g), \(b))"
                )
            }
        }

        return nil
    }
}
