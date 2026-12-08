#!/usr/bin/env swift
// Renders the procwatch app icon: charcoal rounded-square background with the
// orange (#ff9500) waveform glyph, writes a full .iconset, then packages it
// into Resources/AppIcon.icns via iconutil. Run: swift Scripts/make-app-icon.swift

import AppKit
import Foundation

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // Scripts/
    .deletingLastPathComponent()   // repo root
let iconsetDir = root.appendingPathComponent(".build/AppIcon.iconset")
let outputIcns = root.appendingPathComponent("Resources/AppIcon.icns")

let charcoal = NSColor(srgbRed: 0.106, green: 0.106, blue: 0.118, alpha: 1.0) // ~#1b1b1e
let signalOrange = NSColor(srgbRed: 1.0, green: 0.584, blue: 0.0, alpha: 1.0) // #ff9500

let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

/// The waveform symbol tinted to the signal orange, via sourceAtop compositing.
func tintedSymbol(pointSize: CGFloat) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .bold)
    guard let base = NSImage(systemSymbolName: "waveform", accessibilityDescription: "procwatch")?
        .withSymbolConfiguration(config) else {
        fatalError("waveform symbol unavailable")
    }
    let size = base.size
    let tinted = NSImage(size: size)
    tinted.lockFocus()
    base.draw(at: .zero, from: NSRect(origin: .zero, size: size), operation: .sourceOver, fraction: 1)
    signalOrange.set()
    NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
    tinted.unlockFocus()
    return tinted
}

func renderIcon(pixels: Int) -> Data {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { fatalError("bitmap rep allocation failed") }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let side = CGFloat(pixels)
    let radius = side * 0.22
    let background = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: side, height: side),
                                  xRadius: radius, yRadius: radius)
    charcoal.setFill()
    background.fill()

    let glyph = tintedSymbol(pointSize: side * 0.55)
    let glyphSize = glyph.size
    let origin = NSPoint(x: (side - glyphSize.width) / 2, y: (side - glyphSize.height) / 2)
    glyph.draw(at: origin, from: NSRect(origin: .zero, size: glyphSize),
               operation: .sourceOver, fraction: 1)

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("png encoding failed")
    }
    return png
}

try? FileManager.default.removeItem(at: iconsetDir)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
for entry in sizes {
    let png = renderIcon(pixels: entry.pixels)
    try png.write(to: iconsetDir.appendingPathComponent("\(entry.name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetDir.path, "-o", outputIcns.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }

print("Wrote \(outputIcns.path)")