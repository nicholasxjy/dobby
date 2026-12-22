import AppKit
import DobbyCore
import Testing
@testable import Dobby

@MainActor
@Suite struct MenuBarReadoutTests {
    @Test func statsReadoutIsNonTemplateColorImage() {
        let summary = MenuBarSummary(
            cpu: 0.22,
            memory: MemoryStats(usedBytes: 36 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .normal),
            portCount: 27,
            network: NetworkRate(upload: 21 * 1024, download: 457 * 1024)
        )
        let image = MenuBarReadout.image(for: summary, items: .all)
        #expect(image.isTemplate == false)
        #expect(image.size.width == MenuBarReadout.layoutWidth(for: .all))
    }

    @Test func emptyItemsFallsBackToTemplateAppIcon() {
        let summary = MenuBarSummary(cpu: 0.5, memory: nil, portCount: 4)
        let image = MenuBarReadout.image(for: summary, items: [])
        #expect(image.isTemplate == true)
    }

    @Test func widthDoesNotJitterAcrossExtremeValuesOrAlerts() {
        let minimal = MenuBarSummary(
            cpu: 0.0,
            memory: MemoryStats(usedBytes: 0, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .normal),
            portCount: 0,
            network: NetworkRate(upload: 0, download: 0)
        )
        let typical = MenuBarSummary(
            cpu: 0.22,
            memory: MemoryStats(usedBytes: 36 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .normal),
            portCount: 27,
            network: NetworkRate(upload: 21 * 1024, download: 457 * 1024)
        )
        let extreme = MenuBarSummary(
            cpu: 1.0,
            memory: MemoryStats(usedBytes: 64 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .critical),
            portCount: 999,
            newNetworkPorts: ["node :3000"],
            network: NetworkRate(upload: 1024 * 1024 * 1024, download: 1024 * 1024 * 1024)
        )

        let wMin = MenuBarReadout.image(for: minimal, items: .all).size.width
        let wTyp = MenuBarReadout.image(for: typical, items: .all).size.width
        let wExt = MenuBarReadout.image(for: extreme, items: .all).size.width
        let wHighlighted = MenuBarReadout.image(for: extreme, items: .all, isHighlighted: true).size.width

        #expect(wMin == wTyp)
        #expect(wTyp == wExt)
        #expect(wExt == wHighlighted)
        #expect(wMin <= 235)
    }

    @Test(arguments: [
        (count: 999, expected: "999"),
        (count: 1_000, expected: "1k+"),
        (count: 12_345, expected: "12k"),
        (count: 123_456, expected: "99k+"),
    ])
    func highPortCountsNeverOverlapIconOrLoseExactDescription(count: Int, expected: String) throws {
        let normal = MenuBarSummary(
            cpu: 0.22,
            memory: MemoryStats(usedBytes: 36 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .normal),
            portCount: count,
            network: NetworkRate(upload: 21 * 1024, download: 457 * 1024)
        )
        let alert = MenuBarSummary(
            cpu: 0.22,
            memory: MemoryStats(usedBytes: 56 << 30, totalBytes: 64 << 30, appBytes: 0, wiredBytes: 0, compressedBytes: 0, pressure: .warning),
            portCount: count,
            newNetworkPorts: ["node :8080"],
            network: NetworkRate(upload: 21 * 1024, download: 457 * 1024)
        )

        #expect(MenuBarReadout.formattedPorts(String(count)) == expected)

        for summary in [normal, alert] {
            let layout = try #require(MenuBarReadout.portsLayout(for: summary, items: .all))
            #expect(layout.renderedText == expected)
            #expect(layout.renderedTextRect.minX >= layout.iconRect.maxX + 2.5)
            #expect(layout.renderedTextRect.maxX <= layout.textSlotRect.maxX)

            let image = MenuBarReadout.image(for: summary, items: .all)
            #expect(image.size.width == MenuBarReadout.layoutWidth(for: .all))
            #expect(image.accessibilityDescription?.contains("\(count) ports") == true)
        }

        // Rasterize the normal (non-pill) readout at 2x onto a clear canvas and confirm
        // the pixel gutter between the ports icon and text slot has zero painted pixels.
        let image = MenuBarReadout.image(for: normal, items: .all)
        let layout = try #require(MenuBarReadout.portsLayout(for: normal, items: .all))
        let scale = 2
        let pixelsWide = Int(ceil(image.size.width)) * scale
        let pixelsHigh = Int(ceil(image.size.height)) * scale
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: image.size).fill()
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            image.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()

        let gutterStartX = Int(ceil((layout.iconRect.maxX + 0.5) * CGFloat(scale)))
        let gutterEndX = Int(floor((layout.textSlotRect.minX - 0.5) * CGFloat(scale)))
        #expect(gutterStartX <= gutterEndX)
        for px in gutterStartX...gutterEndX {
            for py in 0..<pixelsHigh {
                let alpha = rep.colorAt(x: px, y: py)?.alphaComponent ?? 0
                #expect(alpha == 0, "Expected clear gutter at x=\(px) y=\(py) for count=\(count), found alpha=\(alpha)")
            }
        }
    }
}
