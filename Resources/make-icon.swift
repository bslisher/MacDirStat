#!/usr/bin/env swift
// Generates a 1024x1024 full-bleed macOS squircle treemap mosaic icon for MacDirStat.
import AppKit
import CoreGraphics

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: make-icon.swift <output.png>\n", stderr)
    exit(1)
}
let outPath = CommandLine.arguments[1]

let size = 1024
let canvasRect = CGRect(x: 0, y: 0, width: size, height: size)

guard let cg = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

// Standard macOS icon optical inset (100px -> 824x824) with continuous squircle curvature
let inset: CGFloat = 100
let iconRect = canvasRect.insetBy(dx: inset, dy: inset)
let cornerRadius: CGFloat = 185

// Continuous superellipse-like rounded rect via NSBezierPath (matches macOS icon geometry closely)
let nsPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)
let squircle = CGMutablePath()
var pts = [NSPoint](repeating: .zero, count: 3)
for i in 0..<nsPath.elementCount {
    switch nsPath.element(at: i, associatedPoints: &pts) {
    case .moveTo: squircle.move(to: pts[0])
    case .lineTo: squircle.addLine(to: pts[0])
    case .curveTo, .cubicCurveTo: squircle.addCurve(to: pts[2], control1: pts[0], control2: pts[1])
    case .quadraticCurveTo: squircle.addQuadCurve(to: pts[1], control: pts[0])
    case .closePath: squircle.closeSubpath()
    @unknown default: break
    }
}

// Soft macOS drop shadow behind squircle
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
cg.addPath(squircle)
cg.setFillColor(CGColor(red: 0.14, green: 0.26, blue: 0.52, alpha: 1.0))
cg.fillPath()
cg.restoreGState()

// Clip everything to the squircle — ZERO black border; tiles run full-bleed to every edge!
cg.saveGState()
cg.addPath(squircle)
cg.clip()

// Luminous frosted divider base between tiles (soft light-tinted glass, not harsh black)
let seamGrad = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(red: 0.96, green: 0.98, blue: 1.00, alpha: 1.0),
        CGColor(red: 0.84, green: 0.88, blue: 0.95, alpha: 1.0)
    ] as CFArray,
    locations: [0, 1]
)!
cg.drawLinearGradient(seamGrad, start: CGPoint(x: iconRect.midX, y: iconRect.maxY), end: CGPoint(x: iconRect.midX, y: iconRect.minY), options: [])

struct Tile {
    let rx: CGFloat, ry: CGFloat, rw: CGFloat, rh: CGFloat
    let top: CGColor, bottom: CGColor
    let edgeLeft: Bool, edgeRight: Bool, edgeBottom: Bool, edgeTop: Bool
}

// Full-bleed golden-ratio treemap mosaic (coordinates from bottom-left in CoreGraphics)
let tiles: [Tile] = [
    // Top-left hero blue
    Tile(rx: 0.00, ry: 0.37, rw: 0.57, rh: 0.63,
         top: CGColor(red: 0.24, green: 0.64, blue: 1.00, alpha: 1),
         bottom: CGColor(red: 0.04, green: 0.41, blue: 0.94, alpha: 1),
         edgeLeft: true, edgeRight: false, edgeBottom: false, edgeTop: true),

    // Bottom-left vibrant teal
    Tile(rx: 0.00, ry: 0.00, rw: 0.35, rh: 0.37,
         top: CGColor(red: 0.20, green: 0.85, blue: 0.80, alpha: 1),
         bottom: CGColor(red: 0.04, green: 0.62, blue: 0.65, alpha: 1),
         edgeLeft: true, edgeRight: false, edgeBottom: true, edgeTop: false),

    // Bottom-middle purple
    Tile(rx: 0.35, ry: 0.00, rw: 0.22, rh: 0.37,
         top: CGColor(red: 0.71, green: 0.42, blue: 1.00, alpha: 1),
         bottom: CGColor(red: 0.49, green: 0.22, blue: 0.88, alpha: 1),
         edgeLeft: false, edgeRight: false, edgeBottom: true, edgeTop: false),

    // Top-right warm amber-orange
    Tile(rx: 0.57, ry: 0.53, rw: 0.43, rh: 0.47,
         top: CGColor(red: 1.00, green: 0.66, blue: 0.18, alpha: 1),
         bottom: CGColor(red: 0.95, green: 0.42, blue: 0.08, alpha: 1),
         edgeLeft: false, edgeRight: true, edgeBottom: false, edgeTop: true),

    // Mid-right coral-rose
    Tile(rx: 0.57, ry: 0.23, rw: 0.24, rh: 0.30,
         top: CGColor(red: 1.00, green: 0.34, blue: 0.50, alpha: 1),
         bottom: CGColor(red: 0.86, green: 0.14, blue: 0.36, alpha: 1),
         edgeLeft: false, edgeRight: false, edgeBottom: false, edgeTop: false),

    // Mid-far-right indigo
    Tile(rx: 0.81, ry: 0.23, rw: 0.19, rh: 0.30,
         top: CGColor(red: 0.43, green: 0.47, blue: 1.00, alpha: 1),
         bottom: CGColor(red: 0.27, green: 0.27, blue: 0.86, alpha: 1),
         edgeLeft: false, edgeRight: true, edgeBottom: false, edgeTop: false),

    // Bottom-right fresh emerald-mint
    Tile(rx: 0.57, ry: 0.00, rw: 0.43, rh: 0.23,
         top: CGColor(red: 0.28, green: 0.89, blue: 0.54, alpha: 1),
         bottom: CGColor(red: 0.10, green: 0.69, blue: 0.38, alpha: 1),
         edgeLeft: false, edgeRight: true, edgeBottom: true, edgeTop: false),
]

let halfGap: CGFloat = 5.0  // crisp 10px internal dividers; 0px on outer edges!
let bleed: CGFloat = 12.0   // extend past squircle clip on outer edges so zero gap can ever appear

for t in tiles {
    let minX = iconRect.minX + t.rx * iconRect.width + (t.edgeLeft ? -bleed : halfGap)
    let maxX = iconRect.minX + (t.rx + t.rw) * iconRect.width + (t.edgeRight ? bleed : -halfGap)
    let minY = iconRect.minY + t.ry * iconRect.height + (t.edgeBottom ? -bleed : halfGap)
    let maxY = iconRect.minY + (t.ry + t.rh) * iconRect.height + (t.edgeTop ? bleed : -halfGap)
    let tileRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

    // Crisp inner corners (outer corners are cleanly clipped by the squircle itself)
    let innerRadius: CGFloat = 16
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)

    cg.saveGState()
    cg.addPath(tilePath)
    cg.clip()

    let grad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [t.top, t.bottom] as CFArray,
        locations: [0, 1]
    )!
    cg.drawLinearGradient(
        grad,
        start: CGPoint(x: tileRect.minX, y: tileRect.maxY),
        end: CGPoint(x: tileRect.maxX, y: tileRect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Soft glass inner highlight along top edge of each tile
    let sheenGrad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.24),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray,
        locations: [0, 1]
    )!
    cg.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: tileRect.midX, y: tileRect.maxY),
        end: CGPoint(x: tileRect.midX, y: tileRect.maxY - min(tileRect.height * 0.42, 96)),
        options: []
    )

    // Subtle crisp inner stroke per tile for glass-jewel polish
    cg.addPath(tilePath)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    cg.setLineWidth(3)
    cg.strokePath()

    cg.restoreGState()
}

// Subtle overall Liquid Glass sheen across top half of the icon
let topGlass = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.20),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray,
    locations: [0, 1]
)!
cg.drawLinearGradient(
    topGlass,
    start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
    end: CGPoint(x: iconRect.midX, y: iconRect.midY + 40),
    options: []
)

// Crisp translucent specular inner rim around the squircle
cg.addPath(squircle)
cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
cg.setLineWidth(6)
cg.strokePath()

cg.restoreGState()

guard let cgImage = cg.makeImage() else {
    fputs("Failed to make CGImage\n", stderr)
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outPath))
