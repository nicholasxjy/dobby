import AppKit
import DobbyCore
import Observation

/// The "Show Stats in Menu Bar" setting.
@MainActor
@Observable
final class MenuBarStatsSettings {
    static let shared = MenuBarStatsSettings()

    var isEnabled: Bool {
        didSet { store.isEnabled = isEnabled }
    }
    @ObservationIgnored private let store = MenuBarStatsStore()

    private init() {
        isEnabled = store.isEnabled
    }
}

/// Adaptive digits and semantic symbols. An amber capsule marks pressure or a new LAN port.
/// Hides the redundant leading gauge icon when live stats are shown, and locks every column width so
/// values from `0%`–`100%`, `0`–`999`, `1k+`–`99k+`, `0 B/s`–`1024 MB/s`, and alert toggles produce 0.0 pt horizontal jitter.
/// Port counts >= 1,000 are compactly formatted and draw-time fitted so text can never overlap the icon;
/// the exact full count stays available in the tooltip, VoiceOver description, and Ports view.
@MainActor
enum MenuBarReadout {
    struct PortsLayout: Equatable {
        let iconRect: NSRect
        let textSlotRect: NSRect
        let renderedText: String
        let renderedTextRect: NSRect
    }

    static let appSymbol = "gauge.with.dots.needle.50percent"

    private static let height: CGFloat = 22
    nonisolated private static let gap: CGFloat = 5
    private static let iconTextGap: CGFloat = 2.5
    private static let pillPadding: CGFloat = 4
    private static let valueFontSize: CGFloat = 12
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: valueFontSize, weight: .semibold)
    private static let networkValueFont = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
    private static let networkUnitFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)

    static let appIcon: NSImage = {
        let image = symbol(appSymbol, NSImage.SymbolConfiguration(pointSize: 15, weight: .medium))
        image.isTemplate = true
        image.accessibilityDescription = "Dobby"
        return image
    }()

    private static let cpuIcon = symbol("cpu", NSImage.SymbolConfiguration(pointSize: 12, weight: .medium))
    private static let memoryIcon = symbol("memorychip", NSImage.SymbolConfiguration(pointSize: 12, weight: .medium))
    private static let portsIcon = symbol("network", NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium))
    private static let uploadIcon = symbol("arrow.up", NSImage.SymbolConfiguration(pointSize: 7.5, weight: .bold))
    private static let downloadIcon = symbol("arrow.down", NSImage.SymbolConfiguration(pointSize: 7.5, weight: .bold))

    private static let cpuIconWidth: CGFloat = 12.5
    private static let memoryIconWidth: CGFloat = 14.0
    private static let portsIconWidth: CGFloat = 12.0
    private static let networkIconWidth: CGFloat = 8.0

    // Fixed slot widths guarantee 0.0 pt horizontal jitter across the full dynamic range.
    private static let percentSlotWidth = ceil(NSAttributedString(string: "100%", attributes: [.font: valueFont]).size().width)
    private static let portsSlotWidth = ceil(NSAttributedString(string: "999", attributes: [.font: valueFont]).size().width)
    private static let networkValueWidth = ceil(NSAttributedString(string: "1024", attributes: [.font: networkValueFont]).size().width)
    private static let networkUnitWidth = ceil(NSAttributedString(string: "MB/s", attributes: [.font: networkUnitFont]).size().width)
    private static let networkWidth = networkIconWidth + 2.0 + networkValueWidth + 1.5 + networkUnitWidth

    /// Total width in points for a given item selection (independent of current values and alert state).
    static func layoutWidth(for items: MenuBarItems) -> CGFloat {
        guard !items.isEmpty else { return appIcon.size.width }
        var segments: [CGFloat] = []
        if items.contains(.cpu) {
            segments.append(cpuIconWidth + iconTextGap + percentSlotWidth)
        }
        if items.contains(.memory) {
            segments.append(memoryIconWidth + iconTextGap + percentSlotWidth + pillPadding * 2)
        }
        if items.contains(.ports) {
            segments.append(portsIconWidth + iconTextGap + portsSlotWidth + pillPadding * 2)
        }
        if items.contains(.network) {
            segments.append(networkWidth)
        }
        let total = segments.reduce(0, +) + gap * CGFloat(max(segments.count - 1, 0))
        return ceil(total)
    }

    /// Formats port counts compactly so values >= 1,000 stay legible inside the reserved slot.
    /// Exact counts remain in `summary.description` (tooltip / VoiceOver) and the panel UI.
    nonisolated static func formattedPorts(_ raw: String) -> String {
        guard let count = Int(raw), count >= 1_000 else { return raw }
        if count < 10_000 {
            return "\(count / 1_000)k+"
        }
        if count < 100_000 {
            return "\(count / 1_000)k"
        }
        return "99k+"
    }

    /// Computes exact icon, slot, and rendered-text geometry for the ports item (nil when hidden).
    static func portsLayout(for summary: MenuBarSummary, items: MenuBarItems) -> PortsLayout? {
        guard items.contains(.ports) else { return nil }
        var x: CGFloat = 0
        var needsGap = false
        func addGapIfNeeded() {
            if needsGap { x += gap }
            needsGap = true
        }
        if items.contains(.cpu) {
            addGapIfNeeded()
            x += cpuIconWidth + iconTextGap + percentSlotWidth
        }
        if items.contains(.memory) {
            addGapIfNeeded()
            x += pillPadding + memoryIconWidth + iconTextGap + percentSlotWidth + pillPadding
        }
        addGapIfNeeded()
        x += pillPadding
        let midY = height / 2
        let iconRect = NSRect(x: x, y: midY - 6.0, width: portsIconWidth, height: 12.0)
        x += portsIconWidth + iconTextGap
        let slotRect = NSRect(x: x, y: 0, width: portsSlotWidth, height: height)
        let text = formattedPorts(summary.ports)
        let (font, size) = Self.fittedValueFont(for: text, maxWidth: portsSlotWidth, baseFont: valueFont)
        let baseline = (midY - font.capHeight / 2).rounded() + font.descender
        let drawX = max(x, x + portsSlotWidth - size.width)
        let textRect = NSRect(x: drawX, y: baseline, width: size.width, height: size.height)
        return PortsLayout(iconRect: iconRect, textSlotRect: slotRect, renderedText: text, renderedTextRect: textRect)
    }

    /// Fits `text` into `maxWidth` without changing the reserved slot width.
    nonisolated private static func fittedValueFont(for text: String, maxWidth: CGFloat, baseFont: NSFont) -> (NSFont, NSSize) {
        let baseSize = NSAttributedString(string: text, attributes: [.font: baseFont]).size()
        if baseSize.width <= maxWidth {
            return (baseFont, baseSize)
        }
        var pointSize = max(7.0, floor(baseFont.pointSize * (maxWidth / baseSize.width) * 2.0) / 2.0)
        while pointSize >= 6.0 {
            let candidate = NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .semibold)
            let size = NSAttributedString(string: text, attributes: [.font: candidate]).size()
            if size.width <= maxWidth || pointSize == 6.0 {
                return (candidate, size)
            }
            pointSize -= 0.5
        }
        return (baseFont, baseSize)
    }

    static func image(for summary: MenuBarSummary, items: MenuBarItems, isHighlighted: Bool = false) -> NSImage {
        guard !items.isEmpty else { return appIcon }
        let width = layoutWidth(for: items)
        let valueFont = Self.valueFont
        let networkValueFont = Self.networkValueFont
        let networkUnitFont = Self.networkUnitFont
        let cpuIcon = Self.cpuIcon
        let memoryIcon = Self.memoryIcon
        let portsIcon = Self.portsIcon
        let uploadIcon = Self.uploadIcon
        let downloadIcon = Self.downloadIcon
        let percentSlotWidth = Self.percentSlotWidth
        let portsSlotWidth = Self.portsSlotWidth
        let networkValueWidth = Self.networkValueWidth

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let labelColor: NSColor = isHighlighted ? .white : (isDark ? .white : NSColor(white: 0.08, alpha: 1))
            let secondaryColor: NSColor = isHighlighted
                ? NSColor.white.withAlphaComponent(0.84)
                : labelColor.withAlphaComponent(0.80)

            let cpuColor = Self.tint(light: 0x1264CF, dark: 0x62A8FF, isDark: isDark, highlighted: isHighlighted)
            let memColor = Self.tint(light: 0x10734B, dark: 0x42DC92, isDark: isDark, highlighted: isHighlighted)
            let portColor = Self.tint(light: 0x4560E8, dark: 0x849BFF, isDark: isDark, highlighted: isHighlighted)
            let upColor = Self.tint(light: 0x6F4CE8, dark: 0xB398FF, isDark: isDark, highlighted: isHighlighted)
            let downColor = Self.tint(light: 0x1264CF, dark: 0x62A8FF, isDark: isDark, highlighted: isHighlighted)
            let alertColor = Self.tint(light: 0xD46800, dark: 0xFFB52E, isDark: isDark, highlighted: isHighlighted)
            let alertTextColor: NSColor = isHighlighted ? .white : Self.tint(light: 0x853F00, dark: 0xFFD06A, isDark: isDark, highlighted: false)

            let midY = height / 2
            var x: CGFloat = 0
            var needsGap = false

            func addGapIfNeeded() {
                if needsGap { x += Self.gap }
                needsGap = true
            }

            func drawValue(_ text: String, slotWidth: CGFloat, color: NSColor) {
                let (font, size) = Self.fittedValueFont(for: text, maxWidth: slotWidth, baseFont: valueFont)
                let baseline = (midY - font.capHeight / 2).rounded() + font.descender
                let drawX = max(x, x + slotWidth - size.width)
                let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                attr.draw(at: NSPoint(x: drawX, y: baseline))
                x += slotWidth
            }

            func drawAlertPill(width: CGFloat, active: Bool) {
                guard active else { return }
                let pill = NSRect(x: x, y: midY - 8.5, width: width, height: 17)
                let path = NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2)
                let fill = isHighlighted
                    ? NSColor.white.withAlphaComponent(0.24)
                    : alertColor.withAlphaComponent(isDark ? 0.24 : 0.16)
                let stroke = isHighlighted
                    ? NSColor.white.withAlphaComponent(0.45)
                    : alertColor.withAlphaComponent(isDark ? 0.50 : 0.42)
                fill.setFill()
                path.fill()
                stroke.setStroke()
                path.lineWidth = 0.75
                path.stroke()
            }

            if items.contains(.cpu) {
                addGapIfNeeded()
                Self.drawTinted(cpuIcon, color: cpuColor, rect: NSRect(x: x, y: midY - 6.25, width: cpuIconWidth, height: 12.5))
                x += cpuIconWidth + iconTextGap
                drawValue(summary.cpu, slotWidth: percentSlotWidth, color: labelColor)
            }

            if items.contains(.memory) {
                addGapIfNeeded()
                let isAlert = summary.isMemoryUnderPressure
                let groupInnerWidth = memoryIconWidth + iconTextGap + percentSlotWidth
                drawAlertPill(width: groupInnerWidth + pillPadding * 2, active: isAlert)
                x += pillPadding
                Self.drawTinted(
                    memoryIcon,
                    color: isAlert ? alertColor : memColor,
                    rect: NSRect(x: x, y: midY - 6.5, width: memoryIconWidth, height: 13.0)
                )
                x += memoryIconWidth + iconTextGap
                drawValue(summary.memory, slotWidth: percentSlotWidth, color: isAlert ? alertTextColor : labelColor)
                x += pillPadding
            }

            if items.contains(.ports) {
                addGapIfNeeded()
                let isAlert = !summary.newNetworkPorts.isEmpty
                let groupInnerWidth = portsIconWidth + iconTextGap + portsSlotWidth
                drawAlertPill(width: groupInnerWidth + pillPadding * 2, active: isAlert)
                x += pillPadding
                Self.drawTinted(
                    portsIcon,
                    color: isAlert ? alertColor : portColor,
                    rect: NSRect(x: x, y: midY - 6.0, width: portsIconWidth, height: 12.0)
                )
                x += portsIconWidth + iconTextGap
                drawValue(Self.formattedPorts(summary.ports), slotWidth: portsSlotWidth, color: isAlert ? alertTextColor : labelColor)
                x += pillPadding
            }

            if items.contains(.network) {
                addGapIfNeeded()
                let rows: [(NSImage, String, NSColor)] = [
                    (uploadIcon, summary.upload, upColor),
                    (downloadIcon, summary.download, downColor),
                ]
                for (index, item) in rows.enumerated() {
                    let cy = midY + (index == 0 ? 5.0 : -5.0)
                    Self.drawTinted(item.0, color: item.2, rect: NSRect(x: x, y: cy - 4.0, width: networkIconWidth, height: 8.0))
                    let parts = item.1.split(separator: " ", maxSplits: 1)
                    let value = NSAttributedString(
                        string: String(parts.first ?? "–"),
                        attributes: [.font: networkValueFont, .foregroundColor: labelColor]
                    )
                    let unit = NSAttributedString(
                        string: parts.count > 1 ? String(parts[1]) : "",
                        attributes: [.font: networkUnitFont, .foregroundColor: secondaryColor]
                    )
                    let valueX = x + networkIconWidth + 2.0
                    let netBaseline = (cy - networkValueFont.capHeight / 2).rounded() + networkValueFont.descender
                    value.draw(at: NSPoint(x: valueX + networkValueWidth - value.size().width, y: netBaseline))
                    unit.draw(at: NSPoint(x: valueX + networkValueWidth + 1.5, y: netBaseline))
                }
            }

            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = summary.description
        return image
    }

    nonisolated private static func tint(light: UInt32, dark: UInt32, isDark: Bool, highlighted: Bool) -> NSColor {
        if highlighted { return .white }
        let hex = isDark ? dark : light
        return NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    private static func symbol(_ name: String, _ config: NSImage.SymbolConfiguration) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage()
    }

    /// Draws `icon` filled with `color` inside a transparency layer so only the symbol's pixels receive tint.
    nonisolated private static func drawTinted(_ icon: NSImage, color: NSColor, rect: NSRect) {
        // Preserve the optical proportions of wide glyphs like memorychip in a fixed slot.
        let scale = min(rect.width / max(1, icon.size.width), rect.height / max(1, icon.size.height))
        let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
        let rect = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        guard let context = NSGraphicsContext.current?.cgContext else {
            icon.draw(in: rect)
            return
        }
        context.saveGState()
        context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        icon.draw(in: rect)
        color.setFill()
        rect.fill(using: .sourceAtop)
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
