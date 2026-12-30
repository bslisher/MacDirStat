#!/usr/bin/env swift
// Generates a 1024x1024 macOS squircle treemap icon for MacDirStat.
import AppKit

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: make-icon.swift <output.png>\n", stderr)
    exit(1)
}
let outPath = CommandLine.arguments[1]

let size = CGSize(width: 1024, height: 1024)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 1024,
    pixelsHigh: 1024,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Squircle container with macOS icon margin (100px inset -> 824x824)
let inset: CGFloat = 92
let iconRect = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
let squircle = CGPath(roundedRect: iconRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Subtle drop shadow + dark slate base
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor.black.withAlphaComponent(0.32).cgColor)
cg.addPath(squircle)
cg.setFillColor(NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0).cgColor)
cg.fillPath()
cg.restoreGState()

// Clip to squircle and draw stylized WinDirStat/MacDirStat treemap blocks
cg.saveGState()
cg.addPath(squircle)
cg.clip()

// Subtle top-to-bottom sheen on background
let bgGrad = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(srgbRed: 0.16, green: 0.17, blue: 0.21, alpha: 1).cgColor,
        NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1).cgColor
    ] as CFArray,
    locations: [0, 1]
)!
cg.drawLinearGradient(bgGrad, start: CGPoint(x: 512, y: iconRect.maxY), end: CGPoint(x: 512, y: iconRect.minY), options: [])

let pad: CGFloat = 46
let grid = iconRect.insetBy(dx: pad, dy: pad)
let gap: CGFloat = 18

struct Block {
    let rx: CGFloat, ry: CGFloat, rw: CGFloat, rh: CGFloat
    let top: NSColor, bottom: NSColor
}

// Proportions in [0,1] from bottom-left (CoreGraphics coords)
let blocks: [Block] = [
    // Big left blue block (top-left)
    Block(rx: 0.00, ry: 0.36, rw: 0.56, rh: 0.64,
          top: NSColor(srgbRed: 0.25, green: 0.60, blue: 1.00, alpha: 1),
          bottom: NSColor(srgbRed: 0.07, green: 0.40, blue: 0.88, alpha: 1)),
    // Bottom-left teal block
    Block(rx: 0.00, ry: 0.00, rw: 0.36, rh: 0.36,
          top: NSColor(srgbRed: 0.24, green: 0.82, blue: 0.78, alpha: 1),
          bottom: NSColor(srgbRed: 0.08, green: 0.60, blue: 0.62, alpha: 1)),
    // Bottom-mid purple block
    Block(rx: 0.36, ry: 0.00, rw: 0.20, rh: 0.36,
          top: NSColor(srgbRed: 0.72, green: 0.42, blue: 0.98, alpha: 1),
          bottom: NSColor(srgbRed: 0.52, green: 0.24, blue: 0.82, alpha: 1)),
    // Top-right warm orange block
    Block(rx: 0.56, ry: 0.52, rw: 0.44, rh: 0.48,
          top: NSColor(srgbRed: 1.00, green: 0.64, blue: 0.22, alpha: 1),
          bottom: NSColor(srgbRed: 0.92, green: 0.42, blue: 0.08, alpha: 1)),
    // Mid-right coral/pink block
    Block(rx: 0.56, ry: 0.22, rw: 0.26, rh: 0.30,
          top: NSColor(srgbRed: 1.00, green: 0.34, blue: 0.52, alpha: 1),
          bottom: NSColor(srgbRed: 0.84, green: 0.16, blue: 0.36, alpha: 1)),
    // Mid-far-right indigo block
    Block(rx: 0.82, ry: 0.22, rw: 0.18, rh: 0.30,
          top: NSColor(srgbRed: 0.44, green: 0.46, blue: 0.98, alpha: 1),
          bottom: NSColor(srgbRed: 0.28, green: 0.28, blue: 0.82, alpha: 1)),
    // Bottom-right mint block
    Block(rx: 0.56, ry: 0.00, rw: 0.44, rh: 0.22,
          top: NSColor(srgbRed: 0.30, green: 0.88, blue: 0.56, alpha: 1),
          bottom: NSColor(srgbRed: 0.12, green: 0.68, blue: 0.38, alpha: 1)),
]

for b in blocks {
    let raw = CGRect(
        x: grid.minX + b.rx * grid.width,
        y: grid.minY + b.ry * grid.height,
        width: b.rw * grid.width,
        height: b.rh * grid.height
    ).insetBy(dx: gap / 2, dy: gap / 2)

    let path = CGPath(roundedRect: raw, cornerWidth: 34, cornerHeight: 34, transform: nil)
    cg.saveGState()
    cg.addPath(path)
    cg.clip()

    let grad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [b.top.cgColor, b.bottom.cgColor] as CFArray,
        locations: [0, 1]
    )!
    cg.drawLinearGradient(grad, start: CGPoint(x: raw.midX, y: raw.maxY), end: CGPoint(x: raw.midX, y: raw.minY), options: [])

    // Subtle specular top highlight
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    cg.setLineWidth(4)
    cg.addPath(path)
    cg.strokePath()
    cg.restoreGState()
}

// Outer inner-rim highlight on squircle
cg.addPath(squircle)
cg.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
cg.setLineWidth(6)
cg.strokePath()
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
