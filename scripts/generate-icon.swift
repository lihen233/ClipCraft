#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders ClipCraft's "Ceramic Ivory" application icon (Variant C).
//
// Usage: swift generate-icon.swift <output.png>
//
// The canvas is 1024x1024 with a transparent background and macOS' bottom-left
// origin, matching the geometry recorded in
// .scratch/clipcraft-release-packaging/issues/01-release-packaging-icon-versioning-signing.md

let canvasSide: CGFloat = 1024

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: generate-icon.swift <output.png>\n".utf8))
    exit(64)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

guard let context = CGContext(
    data: nil,
    width: Int(canvasSide),
    height: Int(canvasSide),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    FileHandle.standardError.write(Data("error: cannot create a \(Int(canvasSide))x\(Int(canvasSide)) bitmap context\n".utf8))
    exit(1)
}

context.setShouldAntialias(true)
context.setAllowsAntialiasing(true)
context.clear(CGRect(x: 0, y: 0, width: canvasSide, height: canvasSide))

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
}

func makeGradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    let colors = stops.map(\.1) as CFArray
    let locations = stops.map(\.0)
    guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) else {
        fatalError("cannot create gradient")
    }
    return gradient
}

func superellipsePath(in rect: CGRect, exponent: CGFloat, samples: Int = 720) -> CGPath {
    let path = CGMutablePath()
    let radiusX = rect.width / 2
    let radiusY = rect.height / 2
    let centerX = rect.midX
    let centerY = rect.midY
    let power = 2 / exponent

    for step in 0...samples {
        let angle = 2 * CGFloat.pi * CGFloat(step) / CGFloat(samples)
        let cosine = cos(angle)
        let sine = sin(angle)
        let x = centerX + radiusX * copysign(pow(abs(cosine), power), cosine)
        let y = centerY + radiusY * copysign(pow(abs(sine), power), sine)
        if step == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }

    path.closeSubpath()
    return path
}

/// Fills a path with a vertical gradient, optionally casting a shadow and
/// stroking a border. The shadow needs a transparency layer: a plain clip
/// would clip the shadow away.
func fill(
    _ path: CGPath,
    gradient stops: [(CGFloat, CGColor)],
    from start: CGPoint,
    to end: CGPoint,
    shadow: (offset: CGSize, blur: CGFloat, color: CGColor)? = nil,
    border: (width: CGFloat, color: CGColor)? = nil
) {
    context.saveGState()
    if let shadow {
        context.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
    }
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        makeGradient(stops),
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    if shadow != nil {
        context.endTransparencyLayer()
    }
    context.restoreGState()

    if let border {
        stroke(path, width: border.width, color: border.color)
    }
}

func stroke(_ path: CGPath, width: CGFloat, color: CGColor) {
    context.saveGState()
    context.addPath(path)
    context.setStrokeColor(color)
    context.setLineWidth(width)
    context.strokePath()
    context.restoreGState()
}

func fill(_ path: CGPath, color: CGColor) {
    context.saveGState()
    context.addPath(path)
    context.setFillColor(color)
    context.fillPath()
    context.restoreGState()
}

func clipped(to path: CGPath, _ draw: () -> Void) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    draw()
    context.restoreGState()
}

// MARK: - Outer squircle base

let outerRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let outerPath = superellipsePath(in: outerRect, exponent: 4.6)

fill(
    outerPath,
    gradient: [
        (0.0, color(232, 235, 241)),
        (0.5, color(246, 247, 250)),
        (1.0, color(255, 255, 255)),
    ],
    from: CGPoint(x: outerRect.midX, y: outerRect.minY),
    to: CGPoint(x: outerRect.midX, y: outerRect.maxY),
    shadow: (CGSize(width: 0, height: -22), 36, color(0, 0, 0, 0.28))
)

// Subtle top radial sheen inside the squircle.
clipped(to: outerPath) {
    context.drawRadialGradient(
        makeGradient([(0.0, color(255, 255, 255, 0.90)), (1.0, color(255, 255, 255, 0))]),
        startCenter: CGPoint(x: outerRect.midX, y: outerRect.maxY),
        startRadius: 0,
        endCenter: CGPoint(x: outerRect.midX, y: outerRect.maxY),
        endRadius: 620,
        options: []
    )
}

// 6px inner border hugging the squircle edge.
stroke(superellipsePath(in: outerRect.insetBy(dx: 3, dy: 3), exponent: 4.6), width: 6, color: color(0, 0, 0, 0.08))

// MARK: - Clipboard board

let boardRect = CGRect(x: 274, y: 206, width: 476, height: 556)
let boardPath = CGPath(roundedRect: boardRect, cornerWidth: 64, cornerHeight: 64, transform: nil)

fill(
    boardPath,
    gradient: [
        (0.0, color(32, 36, 44)),
        (1.0, color(54, 60, 72)),
    ],
    from: CGPoint(x: boardRect.midX, y: boardRect.minY),
    to: CGPoint(x: boardRect.midX, y: boardRect.maxY),
    shadow: (CGSize(width: 0, height: -18), 34, color(0, 0, 0, 0.20)),
    border: (2, color(255, 255, 255, 0.22))
)

// MARK: - Paper sheet

let sheetRect = CGRect(x: 314, y: 246, width: 396, height: 468)
let sheetPath = CGPath(roundedRect: sheetRect, cornerWidth: 38, cornerHeight: 38, transform: nil)

fill(
    sheetPath,
    gradient: [
        (0.0, color(246, 248, 252)),
        (1.0, color(255, 255, 255)),
    ],
    from: CGPoint(x: sheetRect.midX, y: sheetRect.minY),
    to: CGPoint(x: sheetRect.midX, y: sheetRect.maxY),
    shadow: (CGSize(width: 0, height: -4), 10, color(0, 0, 0, 0.14))
)

// MARK: - Text lines

let lineInset: CGFloat = 56
let lineHeight: CGFloat = 24
let lineWidths: [CGFloat] = [0.72, 0.96, 0.84, 0.58]
let lineColors: [CGColor] = [
    color(245, 142, 34, 0.95),
    color(60, 66, 78, 0.72),
    color(145, 152, 166, 0.45),
    color(145, 152, 166, 0.45),
]
let lineInnerWidth = sheetRect.width - lineInset * 2
var lineTop = sheetRect.maxY - 122

for (widthRatio, lineColor) in zip(lineWidths, lineColors) {
    let lineRect = CGRect(
        x: sheetRect.minX + lineInset,
        y: lineTop - lineHeight,
        width: lineInnerWidth * widthRatio,
        height: lineHeight
    )
    fill(CGPath(roundedRect: lineRect, cornerWidth: 12, cornerHeight: 12, transform: nil), color: lineColor)
    lineTop -= 56
}

// MARK: - Warm amber clasp

let claspRect = CGRect(x: 410, y: 710, width: 204, height: 86)
let claspPath = CGPath(roundedRect: claspRect, cornerWidth: 30, cornerHeight: 30, transform: nil)

fill(
    claspPath,
    gradient: [
        (0.0, color(232, 122, 22)),
        (1.0, color(255, 174, 66)),
    ],
    from: CGPoint(x: claspRect.midX, y: claspRect.minY),
    to: CGPoint(x: claspRect.midX, y: claspRect.maxY),
    shadow: (CGSize(width: 0, height: -10), 16, color(140, 64, 0, 0.28)),
    border: (3, color(255, 255, 255, 0.45))
)

// Clasp slot
fill(CGPath(roundedRect: CGRect(x: 478, y: 742, width: 68, height: 22), cornerWidth: 11, cornerHeight: 11, transform: nil), color: color(255, 255, 255, 0.92))

// MARK: - Encode PNG

guard let image = context.makeImage() else {
    FileHandle.standardError.write(Data("error: cannot snapshot the icon bitmap\n".utf8))
    exit(1)
}

guard let destination = CGImageDestinationCreateWithURL(
    outputURL as CFURL,
    UTType.png.identifier as CFString,
    1,
    nil
) else {
    FileHandle.standardError.write(Data("error: cannot open \(outputURL.path) for writing\n".utf8))
    exit(1)
}

CGImageDestinationAddImage(destination, image, nil)

guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("error: cannot write \(outputURL.path)\n".utf8))
    exit(1)
}

print("Rendered Ceramic Ivory icon at \(outputURL.path)")
