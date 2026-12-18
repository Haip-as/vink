#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp Apple-native macOS squircle AppIcon featuring the Vink Buddy
// at all required .iconset resolutions and packs them into Resources/AppIcon.icns.

let args = CommandLine.arguments
let outputICNSPath = args.count > 1 ? args[1] : "Resources/AppIcon.icns"

func drawVinkIcon(pixelSize: Int) -> NSBitmapImageRep {
    let s = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS icon safe inset (~10% padding around the squircle)
    let inset = s * 0.095
    let box = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = box.width * 0.245

    let squirclePath = NSBezierPath(roundedRect: box, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle elevation shadow behind squircle
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.024),
        blur: s * 0.055,
        color: NSColor(calibratedWhite: 0, alpha: 0.30).cgColor
    )
    NSColor(calibratedRed: 0.34, green: 0.38, blue: 0.86, alpha: 1.0).setFill()
    squirclePath.fill()
    cg.restoreGState()

    // Clip to squircle for rich Apple gradient & specular highlight
    cg.saveGState()
    squirclePath.addClip()

    let colors = [
        NSColor(calibratedRed: 0.50, green: 0.56, blue: 0.99, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.37, green: 0.41, blue: 0.88, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.28, green: 0.31, blue: 0.76, alpha: 1.0).cgColor
    ] as CFArray
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0])!
    cg.drawLinearGradient(
        gradient,
        start: CGPoint(x: box.midX, y: box.maxY),
        end: CGPoint(x: box.midX, y: box.minY),
        options: []
    )

    // Soft radial top-left warm gloss
    let glowColors = [
        NSColor.white.withAlphaComponent(0.24).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        radial,
        startCenter: CGPoint(x: box.minX + box.width * 0.28, y: box.maxY - box.height * 0.14),
        startRadius: 0,
        endCenter: CGPoint(x: box.minX + box.width * 0.30, y: box.maxY - box.height * 0.16),
        endRadius: box.width * 0.65,
        options: []
    )

    // Subtle inner specular rim
    let rimPath = NSBezierPath(roundedRect: box.insetBy(dx: s * 0.008, dy: s * 0.008), xRadius: cornerRadius * 0.96, yRadius: cornerRadius * 0.96)
    rimPath.lineWidth = max(1.0, s * 0.015)
    NSColor.white.withAlphaComponent(0.22).setStroke()
    rimPath.stroke()

    cg.restoreGState()

    // Cute Vink Buddy eyes (slight cheerful glance right toward the warm wave sparkle)
    let eyeW = box.width * 0.125
    let eyeH = box.height * 0.175
    let eyeY = box.midY + box.height * 0.03
    let leftEyeX = box.midX - box.width * 0.175
    let rightEyeX = box.midX + box.width * 0.095

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.010),
        blur: s * 0.020,
        color: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.45, alpha: 0.35).cgColor
    )
    NSColor.white.setFill()
    NSBezierPath(roundedRect: CGRect(x: leftEyeX, y: eyeY, width: eyeW, height: eyeH), xRadius: eyeW / 2, yRadius: eyeW / 2).fill()
    NSBezierPath(roundedRect: CGRect(x: rightEyeX, y: eyeY, width: eyeW, height: eyeH), xRadius: eyeW / 2, yRadius: eyeW / 2).fill()
    cg.restoreGState()

    // Soft rosy cheek blushes
    let cheekW = box.width * 0.12
    let cheekH = box.height * 0.075
    let cheekY = box.midY - box.height * 0.09
    NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.64, alpha: 0.55).setFill()
    NSBezierPath(ovalIn: CGRect(x: box.midX - box.width * 0.30, y: cheekY, width: cheekW, height: cheekH)).fill()
    NSBezierPath(ovalIn: CGRect(x: box.midX + box.width * 0.21, y: cheekY, width: cheekW, height: cheekH)).fill()

    // Warm friendly smile
    let smile = NSBezierPath()
    let smileY = box.midY - box.height * 0.115
    let smileHalfW = box.width * 0.145
    smile.move(to: CGPoint(x: box.midX - smileHalfW + box.width * 0.015, y: smileY))
    smile.curve(
        to: CGPoint(x: box.midX + smileHalfW + box.width * 0.015, y: smileY),
        controlPoint1: CGPoint(x: box.midX - smileHalfW * 0.45 + box.width * 0.015, y: smileY - box.height * 0.125),
        controlPoint2: CGPoint(x: box.midX + smileHalfW * 0.45 + box.width * 0.015, y: smileY - box.height * 0.125)
    )
    smile.lineWidth = max(1.5, box.width * 0.068)
    smile.lineCapStyle = .round
    NSColor.white.setStroke()
    smile.stroke()

    // Playful warm apricot "Vink" sparkle/beacon tucked at top-right corner of the icon
    let badgeDiameter = box.width * 0.25
    let badgeCenter = CGPoint(x: box.maxX - box.width * 0.08, y: box.maxY - box.height * 0.08)
    let badgeRect = CGRect(
        x: badgeCenter.x - badgeDiameter / 2,
        y: badgeCenter.y - badgeDiameter / 2,
        width: badgeDiameter,
        height: badgeDiameter
    )

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.032,
        color: NSColor(calibratedRed: 0.55, green: 0.22, blue: 0.0, alpha: 0.35).cgColor
    )
    let badgePath = NSBezierPath(ovalIn: badgeRect)
    NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.24, alpha: 1.0).setFill()
    badgePath.fill()
    cg.restoreGState()

    // 4-point white star sparkle inside the warm apricot badge
    let starR = badgeDiameter * 0.30
    let starInner = starR * 0.34
    let star = NSBezierPath()
    for i in 0..<8 {
        let angle = CGFloat(i) * (.pi / 4.0)
        let r = (i % 2 == 0) ? starR : starInner
        let pt = CGPoint(x: badgeCenter.x + cos(angle) * r, y: badgeCenter.y + sin(angle) * r)
        if i == 0 { star.move(to: pt) } else { star.line(to: pt) }
    }
    star.close()
    NSColor.white.setFill()
    star.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("VinkIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, size) in specs {
    let rep = drawVinkIcon(pixelSize: size)
    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: tempDir.appendingPathComponent(filename))
}

let outURL = URL(fileURLWithPath: outputICNSPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", tempDir.path, "-o", outURL.path]
try iconutil.run()
iconutil.waitUntilExit()

try? FileManager.default.removeItem(at: tempDir)

if iconutil.terminationStatus == 0 {
    print("Generated \(outURL.path)")
} else {
    fputs("iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(1)
}
