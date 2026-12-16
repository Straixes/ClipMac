import AppKit
import CoreGraphics

func renderIcon(size: Int) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    nsCtx.imageInterpolation = .high
    NSGraphicsContext.current = nsCtx
    let cg = nsCtx.cgContext

    let s = CGFloat(size)
    let pad = s * 0.095
    let bodyRect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cornerRadius = bodyRect.width * 0.228

    // 1. Ombre portée externe douce (style squircle macOS Sequoia)
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.026),
        blur: s * 0.055,
        color: NSColor(calibratedWhite: 0.0, alpha: 0.38).cgColor
    )
    let shadowShape = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)
    NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
    shadowShape.fill()
    cg.restoreGState()

    // 2. Châssis graphite anodisé sombre (pas de dégradé néon bleu/violet)
    let chassisPath = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)
    cg.saveGState()
    chassisPath.addClip()

    let chassisGrad = NSGradient(colorsAndLocations:
        (NSColor(calibratedRed: 0.19, green: 0.20, blue: 0.23, alpha: 1.0), 0.0),
        (NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.15, alpha: 1.0), 0.55),
        (NSColor(calibratedRed: 0.09, green: 0.095, blue: 0.11, alpha: 1.0), 1.0)
    )!
    chassisGrad.draw(in: bodyRect, angle: -90)

    // Reflet radial subtil en haut à gauche (lumière studio)
    let glowCenter = NSPoint(x: bodyRect.minX + bodyRect.width * 0.28, y: bodyRect.maxY - bodyRect.height * 0.18)
    let glowGrad = NSGradient(colors: [
        NSColor(calibratedWhite: 1.0, alpha: 0.085),
        NSColor(calibratedWhite: 1.0, alpha: 0.0)
    ])!
    glowGrad.draw(
        fromCenter: glowCenter,
        radius: 0,
        toCenter: glowCenter,
        radius: bodyRect.width * 0.72,
        options: []
    )

    // 3. Composition géométrique interne : Bento / Cartes superposées façon outil natif Mac
    let innerMargin = bodyRect.width * 0.175
    let canvas = bodyRect.insetBy(dx: innerMargin, dy: innerMargin)
    let gap = canvas.width * 0.065

    // Grande carte gauche (Presse-papiers / Fenêtre principale) - verre clair brossé
    let leftW = canvas.width * 0.55 - gap * 0.5
    let leftRect = NSRect(x: canvas.minX, y: canvas.minY, width: leftW, height: canvas.height)
    let cardRadius = canvas.width * 0.135

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.025,
        color: NSColor(calibratedWhite: 0.0, alpha: 0.35).cgColor
    )
    let leftPath = NSBezierPath(roundedRect: leftRect, xRadius: cardRadius, yRadius: cardRadius)
    let silverGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.97, alpha: 0.96),
        NSColor(calibratedRed: 0.82, green: 0.84, blue: 0.87, alpha: 0.94)
    ])!
    silverGrad.draw(in: leftPath, angle: -90)
    cg.restoreGState()

    // Petites lignes typographiques minimalistes dans la carte gauche
    let lineInsetX = leftRect.width * 0.22
    let lineH = max(1.0, s * 0.026)
    let line1 = NSRect(
        x: leftRect.minX + lineInsetX,
        y: leftRect.maxY - leftRect.height * 0.28,
        width: leftRect.width * 0.56,
        height: lineH
    )
    let line2 = NSRect(
        x: leftRect.minX + lineInsetX,
        y: leftRect.maxY - leftRect.height * 0.44,
        width: leftRect.width * 0.40,
        height: lineH
    )
    let line3 = NSRect(
        x: leftRect.minX + lineInsetX,
        y: leftRect.maxY - leftRect.height * 0.60,
        width: leftRect.width * 0.48,
        height: lineH
    )
    NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.78).setFill()
    NSBezierPath(roundedRect: line1, xRadius: lineH * 0.5, yRadius: lineH * 0.5).fill()
    NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 0.38).setFill()
    NSBezierPath(roundedRect: line2, xRadius: lineH * 0.5, yRadius: lineH * 0.5).fill()
    NSBezierPath(roundedRect: line3, xRadius: lineH * 0.5, yRadius: lineH * 0.5).fill()

    // Colonne droite : 2 tuiles modulaires superposées
    let rightX = leftRect.maxX + gap
    let rightW = canvas.maxX - rightX
    let tileH = (canvas.height - gap) * 0.5

    // Tuile haut-droite : pastille ambre/cuivre chaud (interrupteur actif façon matériel Braun / Teenage Engineering)
    let topRightRect = NSRect(x: rightX, y: canvas.minY + tileH + gap, width: rightW, height: tileH)
    let topRightPath = NSBezierPath(roundedRect: topRightRect, xRadius: cardRadius, yRadius: cardRadius)
    let amberGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.98, green: 0.60, blue: 0.24, alpha: 1.0),
        NSColor(calibratedRed: 0.89, green: 0.43, blue: 0.14, alpha: 1.0)
    ])!
    amberGrad.draw(in: topRightPath, angle: -90)

    // Petit cercle indicateur blanc cassé au centre de la tuile ambre
    let dotR = topRightRect.width * 0.18
    let dotRect = NSRect(
        x: topRightRect.midX - dotR,
        y: topRightRect.midY - dotR,
        width: dotR * 2,
        height: dotR * 2
    )
    NSColor(calibratedWhite: 1.0, alpha: 0.92).setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    // Tuile bas-droite : verre fumé secondaire
    let botRightRect = NSRect(x: rightX, y: canvas.minY, width: rightW, height: tileH)
    let botRightPath = NSBezierPath(roundedRect: botRightRect, xRadius: cardRadius, yRadius: cardRadius)
    let slateGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.32, green: 0.34, blue: 0.39, alpha: 0.95),
        NSColor(calibratedRed: 0.23, green: 0.25, blue: 0.29, alpha: 0.95)
    ])!
    slateGrad.draw(in: botRightPath, angle: -90)

    let borderSub = NSBezierPath(roundedRect: botRightRect.insetBy(dx: max(0.5, s * 0.004), dy: max(0.5, s * 0.004)), xRadius: cardRadius, yRadius: cardRadius)
    borderSub.lineWidth = max(0.75, s * 0.008)
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    borderSub.stroke()

    // Petit curseur minimaliste dans la tuile bas-droite
    let barW = botRightRect.width * 0.54
    let barH = max(1.0, s * 0.026)
    let barRect = NSRect(
        x: botRightRect.midX - barW * 0.5,
        y: botRightRect.midY - barH * 0.5,
        width: barW,
        height: barH
    )
    NSColor(calibratedWhite: 1.0, alpha: 0.70).setFill()
    NSBezierPath(roundedRect: barRect, xRadius: barH * 0.5, yRadius: barH * 0.5).fill()

    // 4. Biseau spéculaire fin autour du châssis squircle
    let rimInset = max(0.5, s * 0.005)
    let rimPath = NSBezierPath(
        roundedRect: bodyRect.insetBy(dx: rimInset, dy: rimInset),
        xRadius: cornerRadius - rimInset,
        yRadius: cornerRadius - rimInset
    )
    rimPath.lineWidth = max(0.8, s * 0.010)
    NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
    rimPath.stroke()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let chunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

var body = Data()
for (tag, px) in chunks {
    if let png = renderIcon(size: px) {
        body.append(contentsOf: tag.utf8)
        appendUInt32BE(UInt32(8 + png.count), to: &body)
        body.append(png)
    }
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

let outputPath: String
if let argPath = CommandLine.arguments.dropFirst().first, !argPath.isEmpty {
    outputPath = argPath
} else {
    let scriptURL = URL(fileURLWithPath: #filePath)
    outputPath = scriptURL
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/AppIcon.icns")
        .path
}
let outputURL = URL(fileURLWithPath: outputPath)
try icns.write(to: outputURL, options: .atomic)
print("Generated \(outputURL.path) (\(icns.count) bytes)")
