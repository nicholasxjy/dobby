// Draws Dobby's Liquid Glass app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift [output.icns] [preview.png]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// A smooth curve through `points` (Catmull-Rom as cubic Béziers).
func smoothPath(through points: [CGPoint]) -> CGMutablePath {
    let path = CGMutablePath()
    path.move(to: points[0])
    for i in 0..<points.count - 1 {
        let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
        path.addCurve(
            to: p2,
            control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
            control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        )
    }
    return path
}

func drawIcon(in ctx: CGContext) {
    // Canvas is 1024×1024, origin bottom-left; tile follows the macOS icon grid.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = roundedRect(tile, 190)

    // Soft outer elevation shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: color(0x061636, 0.34))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0x1D5ED4))
    ctx.fillPath()
    ctx.restoreGState()

    // Base oceanic-blue → indigo Liquid Glass gradient + luminous ambient glows.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    let baseGrad = CGGradient(
        colorsSpace: srgb,
        colors: [color(0x3B9DFF), color(0x1C5FE0), color(0x2E3AB8)] as CFArray,
        locations: [0.0, 0.56, 1.0]
    )!
    ctx.drawLinearGradient(baseGrad, start: CGPoint(x: 200, y: 924), end: CGPoint(x: 824, y: 100), options: [])

    // Top-left specular ambient bloom (Liquid Glass lens feel).
    let cyanGlow = CGGradient(
        colorsSpace: srgb,
        colors: [color(0x9CE8FF, 0.52), color(0x389CFF, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        cyanGlow,
        startCenter: CGPoint(x: 240, y: 810), startRadius: 0,
        endCenter: CGPoint(x: 240, y: 810), endRadius: 520,
        options: [.drawsAfterEndLocation]
    )

    // Bottom-right violet refraction bloom.
    let violetGlow = CGGradient(
        colorsSpace: srgb,
        colors: [color(0x9B6BFF, 0.44), color(0x4535B8, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        violetGlow,
        startCenter: CGPoint(x: 800, y: 210), startRadius: 0,
        endCenter: CGPoint(x: 800, y: 210), endRadius: 460,
        options: [.drawsAfterEndLocation]
    )

    // Outer glass rim bevel.
    ctx.addPath(roundedRect(tile.insetBy(dx: 3, dy: 3), 187))
    ctx.setStrokeColor(color(0xFFFFFF, 0.36))
    ctx.setLineWidth(6)
    ctx.strokePath()
    ctx.restoreGState()

    // Layered frosted glass card inside the tile.
    let card = CGRect(x: 206, y: 224, width: 612, height: 576)
    let cardPath = roundedRect(card, 92)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 44, color: color(0x0B245C, 0.42))
    ctx.addPath(cardPath)
    ctx.setFillColor(color(0xFFFFFF, 0.90))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let glassFill = CGGradient(
        colorsSpace: srgb,
        colors: [color(0xFFFFFF, 0.96), color(0xEEF3FB, 0.88)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(glassFill, start: CGPoint(x: 512, y: card.maxY), end: CGPoint(x: 512, y: card.minY), options: [])

    // Semantic module meters (CPU blue+coral, Memory emerald, Ports indigo+amber).
    let barX = card.minX + 66
    let barWidth = card.width - 132
    let barHeight: CGFloat = 44
    let meters: [[(CGFloat, CGColor)]] = [
        [(0.44, color(0x1D6CE0)), (0.18, color(0xE84B51))],
        [(0.68, color(0x1CA368))],
        [(0.32, color(0x4560E8)), (0.28, color(0xF08A12))],
    ]
    for (row, segments) in meters.enumerated() {
        let y = card.maxY - 94 - CGFloat(row) * 76
        let track = CGRect(x: barX, y: y - barHeight / 2, width: barWidth, height: barHeight)
        ctx.saveGState()
        ctx.addPath(roundedRect(track, barHeight / 2))
        ctx.clip()
        ctx.setFillColor(color(0xDCE4F2, 0.82))
        ctx.fill(track)
        var x = track.minX
        for (fraction, fill) in segments {
            let width = barWidth * fraction
            ctx.setFillColor(fill)
            ctx.fill(CGRect(x: x, y: track.minY, width: width, height: barHeight))
            x += width
        }
        ctx.restoreGState()
    }

    // Stacked luminous history graph in the lower glass chamber.
    let graph = CGRect(x: card.minX, y: card.minY, width: card.width, height: 268)
    ctx.setFillColor(color(0xE9EEF8, 0.65))
    ctx.fill(graph)
    ctx.setFillColor(color(0xFFFFFF, 0.65))
    ctx.fill(CGRect(x: graph.minX, y: graph.maxY - 3, width: graph.width, height: 3))
    for level in [CGFloat(1) / 3, CGFloat(2) / 3] {
        ctx.setFillColor(color(0x8EA2C4, 0.25))
        ctx.fill(CGRect(x: graph.minX, y: graph.minY + graph.height * level - 1.5, width: graph.width, height: 3))
    }

    let total: [CGFloat] = [0.34, 0.42, 0.31, 0.49, 0.40, 0.56, 0.82, 0.52, 0.44, 0.58, 0.47, 0.61, 0.48]
    let user = total.map { $0 * 0.64 }
    func points(_ values: [CGFloat]) -> [CGPoint] {
        values.enumerated().map { i, v in
            CGPoint(x: graph.minX - 10 + CGFloat(i) / CGFloat(values.count - 1) * (graph.width + 20), y: graph.minY + graph.height * v)
        }
    }

    for (values, topHex, botHex, lineHex) in [
        (total, UInt32(0xFF5E65), UInt32(0xFF5E65), UInt32(0xE03E44)),
        (user,  UInt32(0x2F80FF), UInt32(0x2F80FF), UInt32(0x1D6CE0)),
    ] {
        let line = smoothPath(through: points(values))
        let area = line.mutableCopy()!
        area.addLine(to: CGPoint(x: graph.maxX + 10, y: graph.minY))
        area.addLine(to: CGPoint(x: graph.minX - 10, y: graph.minY))
        area.closeSubpath()
        ctx.saveGState()
        ctx.addPath(area)
        ctx.clip()
        let ag = CGGradient(
            colorsSpace: srgb,
            colors: [color(topHex, 0.42), color(botHex, 0.08)] as CFArray,
            locations: [0, 1]
        )!
        ctx.drawLinearGradient(ag, start: CGPoint(x: 0, y: graph.maxY), end: CGPoint(x: 0, y: graph.minY), options: [])
        ctx.restoreGState()

        ctx.addPath(line)
        ctx.setStrokeColor(color(lineHex))
        ctx.setLineWidth(12)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }
    ctx.restoreGState()

    // Crisp specular edge highlight on the inner glass card.
    ctx.saveGState()
    ctx.addPath(roundedRect(card.insetBy(dx: 2.5, dy: 2.5), 89.5))
    ctx.setLineWidth(5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: srgb,
        colors: [color(0xFFFFFF, 0.96), color(0xFFFFFF, 0.30), color(0xFFFFFF, 0.72)] as CFArray,
        locations: [0, 0.55, 1]
    )!
    ctx.drawLinearGradient(rimGrad, start: CGPoint(x: 512, y: card.maxY), end: CGPoint(x: 512, y: card.minY), options: [])
    ctx.restoreGState()
}

func render(pixels: Int) -> CGImage {
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(in: ctx)
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("Could not write \(url.path)") }
}

let args = CommandLine.arguments
let output = URL(fileURLWithPath: args.count > 1 ? args[1] : "Resources/AppIcon.icns")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    writePNG(render(pixels: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    writePNG(render(pixels: points * 2), to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
if args.count > 2 {
    writePNG(render(pixels: 1024), to: URL(fileURLWithPath: args[2]))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output.path)")
