#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

let fileManager = FileManager.default
let rootURL = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let resourcesURL = rootURL.appendingPathComponent("Resources", isDirectory: true)
let icnsURL = resourcesURL.appendingPathComponent("AppIcon.icns")

let tempIconsetURL = fileManager.temporaryDirectory
    .appendingPathComponent("MacPip-\(UUID().uuidString).iconset", isDirectory: true)

try fileManager.createDirectory(at: resourcesURL, withIntermediateDirectories: true)
try fileManager.createDirectory(at: tempIconsetURL, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: tempIconsetURL) }

func renderIcon(pixelSize: Int) -> NSBitmapImageRep {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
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
    ) else {
        fatalError("Failed to allocate bitmap for \(pixelSize)px")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        fatalError("Failed to obtain CGContext")
    }

    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // macOS-style squircle padding (matches Apple's 1024px grid ~80% body)
    let inset = size * 0.095
    let bodyRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = bodyRect.width * 0.225
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft outer shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.018), blur: size * 0.04, color: NSColor.black.withAlphaComponent(0.32).cgColor)
    ctx.addPath(bodyPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.40, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient (deep indigo -> electric sky)
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradientColors = [
        NSColor(calibratedRed: 0.11, green: 0.15, blue: 0.38, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.18, green: 0.34, blue: 0.72, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.17, green: 0.62, blue: 0.94, alpha: 1.0).cgColor
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: bodyRect.minX, y: bodyRect.maxY),
            end: CGPoint(x: bodyRect.maxX, y: bodyRect.minY),
            options: []
        )
    }

    // Subtle top sheen
    let sheenRect = CGRect(x: bodyRect.minX, y: bodyRect.midY, width: bodyRect.width, height: bodyRect.height * 0.5)
    let sheenColors = [
        NSColor.white.withAlphaComponent(0.16).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    if let sheen = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            sheen,
            start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
            end: CGPoint(x: bodyRect.midX, y: sheenRect.minY),
            options: []
        )
    }

    // Secondary stacked ghost card behind main card
    let ghostRect = CGRect(
        x: bodyRect.minX + bodyRect.width * 0.14,
        y: bodyRect.minY + bodyRect.height * 0.25,
        width: bodyRect.width * 0.52,
        height: bodyRect.height * 0.44
    )
    let ghostPath = CGPath(roundedRect: ghostRect, cornerWidth: size * 0.055, cornerHeight: size * 0.055, transform: nil)
    ctx.addPath(ghostPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.24).cgColor)
    ctx.fillPath()

    // Main floating window card sliding toward right edge
    let cardRect = CGRect(
        x: bodyRect.minX + bodyRect.width * 0.21,
        y: bodyRect.minY + bodyRect.height * 0.30,
        width: bodyRect.width * 0.53,
        height: bodyRect.height * 0.44
    )
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: size * 0.055, cornerHeight: size * 0.055, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.012), blur: size * 0.035, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(cardPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Traffic light dots inside card
    let dotRadius = max(size * 0.016, 0.8)
    let dotY = cardRect.maxY - cardRect.height * 0.16
    let dotStartX = cardRect.minX + cardRect.width * 0.14
    let dotGap = dotRadius * 3.1
    let dotColors: [NSColor] = [
        NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1.0),
        NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1.0),
        NSColor(calibratedRed: 0.16, green: 0.79, blue: 0.25, alpha: 1.0)
    ]
    for (idx, color) in dotColors.enumerated() {
        let dotRect = CGRect(
            x: dotStartX + CGFloat(idx) * dotGap - dotRadius,
            y: dotY - dotRadius,
            width: dotRadius * 2,
            height: dotRadius * 2
        )
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: dotRect)
    }

    // Subtle content lines inside card
    let lineColor = NSColor(calibratedRed: 0.16, green: 0.24, blue: 0.48, alpha: 0.16).cgColor
    ctx.setFillColor(lineColor)
    let lineH = max(size * 0.022, 1.0)
    let line1 = CGRect(x: cardRect.minX + cardRect.width * 0.12, y: cardRect.midY - lineH * 0.2, width: cardRect.width * 0.62, height: lineH)
    let line2 = CGRect(x: cardRect.minX + cardRect.width * 0.12, y: line1.minY - lineH * 2.1, width: cardRect.width * 0.44, height: lineH)
    ctx.addPath(CGPath(roundedRect: line1, cornerWidth: lineH / 2, cornerHeight: lineH / 2, transform: nil))
    ctx.addPath(CGPath(roundedRect: line2, cornerWidth: lineH / 2, cornerHeight: lineH / 2, transform: nil))
    ctx.fillPath()

    // Glowing right-edge dock pill
    let pillWidth = bodyRect.width * 0.125
    let pillHeight = bodyRect.height * 0.42
    let pillRect = CGRect(
        x: bodyRect.maxX - pillWidth - bodyRect.width * 0.055,
        y: bodyRect.midY - pillHeight / 2.0,
        width: pillWidth,
        height: pillHeight
    )
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillWidth / 2, cornerHeight: pillWidth / 2, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: size * 0.03, color: NSColor(calibratedRed: 0.52, green: 0.88, blue: 1.0, alpha: 0.75).cgColor)
    ctx.addPath(pillPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Inner border sheen
    ctx.addPath(bodyPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
    ctx.setLineWidth(max(size * 0.008, 1.0))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep
}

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
    let rep = renderIcon(pixelSize: size)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG for \(filename)")
    }
    try pngData.write(to: tempIconsetURL.appendingPathComponent(filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", tempIconsetURL.path, "-o", icnsURL.path]
try process.run()
process.waitUntilExit()

guard process.terminationStatus == 0 else {
    fatalError("iconutil failed with status \(process.terminationStatus)")
}

print("Generated \(icnsURL.path)")
