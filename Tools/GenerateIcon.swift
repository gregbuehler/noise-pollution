#!/usr/bin/env swift
//
// Renders AppIcon.iconset — a rounded-square gradient with a waveform glyph.
// Run: swift Tools/GenerateIcon.swift <output.iconset>
//
// Kept as a standalone script (not a package target) so it never links into the
// shipped binary, and so the Makefile can skip it when the icon already exists.

import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: GenerateIcon.swift <output.iconset>\n".utf8))
    exit(2)
}
let outputDirectory = URL(fileURLWithPath: arguments[1])
try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

/// (filename, pixel dimension) pairs required by `iconutil`.
let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

// AppKit's NSGradient/NSBezierPath are far clearer than raw CoreGraphics here,
// and we already link AppKit for the bitmap rep.
func renderImage(size: CGFloat) -> NSBitmapImageRep? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    // macOS icons sit inside a ~10% margin so they align with system icons.
    let inset = size * 0.085
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    // Approximates the Big Sur squircle closely enough at every raster size.
    let cornerRadius = rect.width * 0.2237
    let squircle = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Background.
    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.45, green: 0.30, blue: 0.92, alpha: 1),
        NSColor(srgbRed: 0.18, green: 0.13, blue: 0.42, alpha: 1),
    ])
    gradient?.draw(in: squircle, angle: -90)

    // Subtle top highlight so the face doesn't read as flat.
    squircle.addClip()
    let sheen = NSGradient(colors: [
        NSColor(white: 1, alpha: 0.20),
        NSColor(white: 1, alpha: 0.0),
    ])
    sheen?.draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)

    // Waveform bars, symmetric about the centre line. Heights chosen to look
    // like a noise burst rather than a tidy sine.
    let heights: [CGFloat] = [0.22, 0.46, 0.80, 0.34, 0.62, 1.0, 0.40, 0.72, 0.28]
    let barArea = rect.insetBy(dx: rect.width * 0.20, dy: rect.height * 0.26)
    let slot = barArea.width / CGFloat(heights.count)
    let barWidth = slot * 0.46
    let radius = barWidth / 2

    NSColor.white.withAlphaComponent(0.95).setFill()
    for (index, fraction) in heights.enumerated() {
        // Keep hairline bars visible at 16px.
        let height = max(barArea.height * fraction, barWidth)
        let x = barArea.minX + slot * CGFloat(index) + (slot - barWidth) / 2
        let y = barArea.midY - height / 2
        let bar = NSBezierPath(
            roundedRect: NSRect(x: x, y: y, width: barWidth, height: height),
            xRadius: radius,
            yRadius: radius
        )
        bar.fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (name, pixels) in variants {
    guard let rep = renderImage(size: CGFloat(pixels)),
          let png = rep.representation(using: .png, properties: [:])
    else {
        FileHandle.standardError.write(Data("failed to render \(name)\n".utf8))
        exit(1)
    }
    let url = outputDirectory.appendingPathComponent("\(name).png")
    try png.write(to: url)
}

print("wrote \(variants.count) icon variants to \(outputDirectory.path)")
