#!/usr/bin/env swift
// Draws the SplashMon app icon (no artwork dependency in the repo history).
//
// Usage: swift Tools/make_icons.swift
//
// Output:
//   App/iOS/Assets.xcassets/AppIcon.appiconset/Icon-1024.png   (single-size universal)
//   App/macOS/Assets.xcassets/AppIcon.appiconset/*.png         (classic full set)
//
// Motif: deep indigo→teal field with an ascending throughput sparkline and a
// bright end-point dot — the product in one glyph.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

// MARK: - Drawing

func drawIcon(size: Int, fullBleed: Bool) -> CGImage? {
    let dim = CGFloat(size)
    guard let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    // Background field.
    let background: CGRect
    let cornerRadius: CGFloat
    if fullBleed {
        background = CGRect(x: 0, y: 0, width: dim, height: dim)
        cornerRadius = 0
    } else {
        let margin = dim * 0.075
        background = CGRect(x: margin, y: margin, width: dim - 2 * margin, height: dim - 2 * margin)
        cornerRadius = background.width * 0.225
    }
    let bgPath = CGPath(roundedRect: background, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    context.addPath(bgPath)
    context.clip()

    let colors = [
        CGColor(red: 0.07, green: 0.10, blue: 0.22, alpha: 1),   // deep indigo
        CGColor(red: 0.05, green: 0.20, blue: 0.26, alpha: 1),   // petrol
        CGColor(red: 0.04, green: 0.30, blue: 0.28, alpha: 1),   // deep teal
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: dim), end: CGPoint(x: dim, y: 0), options: [])
    }

    // Faint horizontal grid lines (monitor feel).
    context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.06))
    context.setLineWidth(dim * 0.006)
    for fraction in [0.30, 0.45, 0.60, 0.75] {
        context.move(to: CGPoint(x: background.minX + dim * 0.10, y: background.minY + dim * fraction))
        context.addLine(to: CGPoint(x: background.maxX - dim * 0.10, y: background.minY + dim * fraction))
        context.strokePath()
    }

    // Sparkline points (unit coords inside the field), ascending with a dip.
    let points: [(CGFloat, CGFloat)] = [
        (0.14, 0.34), (0.26, 0.42), (0.36, 0.38), (0.47, 0.52),
        (0.58, 0.47), (0.70, 0.63), (0.80, 0.60), (0.88, 0.74),
    ]
    func mapped(_ p: (CGFloat, CGFloat)) -> CGPoint {
        CGPoint(
            x: background.minX + background.width * p.0,
            y: background.minY + background.height * p.1)
    }
    let line = CGMutablePath()
    line.move(to: mapped(points[0]))
    for p in points.dropFirst() { line.addLine(to: mapped(p)) }

    // Glow pass, then crisp pass.
    context.setStrokeColor(CGColor(red: 0.35, green: 0.90, blue: 0.75, alpha: 0.25))
    context.setLineWidth(dim * 0.045)
    context.setLineJoin(.round)
    context.setLineCap(.round)
    context.addPath(line)
    context.strokePath()

    context.setStrokeColor(CGColor(red: 0.42, green: 0.95, blue: 0.80, alpha: 1))
    context.setLineWidth(dim * 0.020)
    context.addPath(line)
    context.strokePath()

    // End-point dot with halo.
    let end = mapped(points.last!)
    context.setFillColor(CGColor(red: 0.42, green: 0.95, blue: 0.80, alpha: 0.28))
    context.fillEllipse(in: CGRect(
        x: end.x - dim * 0.045, y: end.y - dim * 0.045, width: dim * 0.09, height: dim * 0.09))
    context.setFillColor(CGColor(red: 0.85, green: 1.0, blue: 0.94, alpha: 1))
    context.fillEllipse(in: CGRect(
        x: end.x - dim * 0.020, y: end.y - dim * 0.020, width: dim * 0.04, height: dim * 0.04))

    return context.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let sink = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        FileHandle.standardError.write("cannot create sink for \(url.path)\n".data(using: .utf8)!)
        return
    }
    CGImageDestinationAddImage(sink, image, nil)
    CGImageDestinationFinalize(sink)
    print("wrote \(url.path)")
}

// MARK: - Outputs

let fm = FileManager.default

// iOS: single-size universal icon (Xcode 15+ format).
let iosDir = root.appendingPathComponent("App/iOS/Assets.xcassets/AppIcon.appiconset")
try? fm.createDirectory(at: iosDir, withIntermediateDirectories: true)
if let ios = drawIcon(size: 1024, fullBleed: true) {
    writePNG(ios, to: iosDir.appendingPathComponent("Icon-1024.png"))
}

// macOS: classic full set.
let macDir = root.appendingPathComponent("App/macOS/Assets.xcassets/AppIcon.appiconset")
try? fm.createDirectory(at: macDir, withIntermediateDirectories: true)
let macEntries: [(pixels: Int, name: String, scale: String, size: String)] = [
    (16, "icon_16.png", "1x", "16x16"),
    (32, "icon_32.png", "2x", "16x16"),
    (32, "icon_32_1x.png", "1x", "32x32"),
    (64, "icon_64.png", "2x", "32x32"),
    (128, "icon_128.png", "1x", "128x128"),
    (256, "icon_256.png", "2x", "128x128"),
    (256, "icon_256_1x.png", "1x", "256x256"),
    (512, "icon_512.png", "2x", "256x256"),
    (512, "icon_512_1x.png", "1x", "512x512"),
    (1024, "icon_1024.png", "2x", "512x512"),
]
var imagesJSON: [[String: String]] = []
for entry in macEntries {
    if let image = drawIcon(size: entry.pixels, fullBleed: false) {
        writePNG(image, to: macDir.appendingPathComponent(entry.name))
    }
    imagesJSON.append([
        "size": entry.size, "idiom": "mac", "filename": entry.name, "scale": entry.scale,
    ])
}
let macContents: [String: Any] = [
    "images": imagesJSON,
    "info": ["version": 1, "author": "make_icons.swift"],
]
let macData = try JSONSerialization.data(withJSONObject: macContents, options: [.prettyPrinted, .sortedKeys])
try macData.write(to: macDir.appendingPathComponent("Contents.json"))
print("macOS Contents.json written with \(imagesJSON.count) entries")