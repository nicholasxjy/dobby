import AppKit
import Combine
import DobbyCore
import SwiftUI

/// Lightweight per-view hover state that works cleanly across builds without extra macro overhead.
@MainActor
final class HoverFlag: ObservableObject {
    @Published var isHovered = false
}

/// Option 1C Liquid Glass palette: native glass shell & chrome paired with stabilized high-contrast
/// data plates so dense rows, tabular numerals, and alerts stay crisp over any wallpaper.
enum Palette {
    /// Solid backdrop used only when Reduce Transparency is enabled.
    static let opaqueBackground = dynamic(light: 0xF0F2F6, dark: 0x16161A)
    /// Stabilized plate for dense tables and graphs (opaque variant under Reduce Transparency / Increase Contrast).
    static let dataPlate = dynamic(light: 0xFFFFFF, dark: 0x1B1B20, lightAlpha: 0.90, darkAlpha: 0.86)
    static let dataPlateOpaque = dynamic(light: 0xFFFFFF, dark: 0x202026)
    /// Subtle backing for unselected vital tiles and toolbar elements.
    static let tilePlate = dynamic(light: 0xFFFFFF, dark: 0x1B1B20, lightAlpha: 0.72, darkAlpha: 0.68)
    /// Slightly higher-contrast backing for the floating inspector card.
    static let inspectorPlate = dynamic(light: 0xFFFFFF, dark: 0x222228, lightAlpha: 0.94, darkAlpha: 0.91)
    /// Frosted backing for footer hints & Settings header/footer so text clears WCAG >= 4.5:1 even over neon stripes.
    static let footerPlate = dynamic(light: 0xFFFFFF, dark: 0x18181D, lightAlpha: 0.82, darkAlpha: 0.80)
    static let surfaceMuted = dynamic(light: 0x000000, dark: 0x000000, lightAlpha: 0.048, darkAlpha: 0.28)
    /// Active segments and subtle elevated chips.
    static let raised = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.96, darkAlpha: 0.18)
    static let hairline = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.11)
    static let border = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.14, darkAlpha: 0.17)
    static let specular = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.62, darkAlpha: 0.18)
    static let fill = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.055, darkAlpha: 0.085)
    static let hover = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.055, darkAlpha: 0.09)
    static let track = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.13)
    static let neutralBar = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.30, darkAlpha: 0.36)

    /// Deepened blue selection fill so white text clears >= 4.6:1 contrast in both light and dark modes.
    static let selection = dynamic(light: 0x0A5ED6, dark: 0x125EC9)
    static let selectedPill = selection.mix(with: .white, by: 0.08, in: .device)

    // Module semantic colors
    static let user = dynamic(light: 0x1D6CE0, dark: 0x5CA2FF)
    static let system = dynamic(light: 0xE03E44, dark: 0xFF6B70)
    static let memory = dynamic(light: 0x188656, dark: 0x3DD68C)
    static let ports = dynamic(light: 0x4560E8, dark: 0x7E96FF)
    static let networkUp = dynamic(light: 0x6F4CE8, dark: 0xA78BFA)

    /// High-contrast section heading color that stays crisp on both light and dark glass surfaces.
    static let sectionLabel = dynamic(light: 0x4A4B54, dark: 0xD6D7DE)
    /// Orange for text; darker in light mode so small text stays readable.
    static let warning = dynamic(light: 0x9A4D00, dark: 0xFFC44D)
    /// Orange for bars, dots, badges, and fills.
    static let warningFill = dynamic(light: 0xD97706, dark: 0xFFB224)
    static let warningSoft = dynamic(light: 0xD97706, dark: 0xFFB224, lightAlpha: 0.14, darkAlpha: 0.18)
    static let critical = dynamic(light: 0xBE1E2D, dark: 0xFF6B70)
    /// White confirmation text needs a deeper red than the warning text on a dark panel.
    static let destructiveFill = dynamic(light: 0xBE1E2D, dark: 0xC02436)
    static let criticalSoft = dynamic(light: 0xE5484D, dark: 0xFF6369, lightAlpha: 0.14, darkAlpha: 0.20)
    static let accentSoft = Color.accentColor.opacity(0.14)

    private static let labelInk = dynamic(light: 0x000000, dark: 0xFFFFFF)

    static func tintedLabel(_ tint: Color) -> Color {
        tint.mix(with: labelInk, by: 0.20, in: .device)
    }

    /// Use an opaque base so the wallpaper and row hover cannot change the label contrast.
    static func tintedFill(_ tint: Color, strength: Double = 0.14) -> Color {
        dataPlateOpaque.mix(with: tint, by: strength, in: .device)
    }

    static func badgeFill(_ tint: Color, scheme: ColorScheme) -> Color {
        tint.mix(with: .black, by: scheme == .dark ? 0.28 : 0.04, in: .device)
    }

    static func cardFill(reduceTransparency: Bool, highContrast: Bool = false) -> Color {
        (reduceTransparency || highContrast) ? dataPlateOpaque : dataPlate
    }

    static func tileFill(reduceTransparency: Bool, highContrast: Bool = false) -> Color {
        (reduceTransparency || highContrast) ? dataPlateOpaque : tilePlate
    }

    static func inspectorFill(reduceTransparency: Bool, highContrast: Bool = false) -> Color {
        (reduceTransparency || highContrast) ? dataPlateOpaque : inspectorPlate
    }

    static func footerFill(reduceTransparency: Bool, highContrast: Bool = false) -> Color {
        (reduceTransparency || highContrast) ? opaqueBackground : footerPlate
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? (darkAlpha ?? lightAlpha) : lightAlpha
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        })
    }
}

/// Option 2B colored squircle badge (System Settings / Control Center feel).
struct SquircleIconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 19
    var symbolSize: CGFloat? = nil
    var isActive = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radius = size * 0.30
        let glyphSize = symbolSize ?? (size * 0.56)
        let fill = Palette.badgeFill(color, scheme: colorScheme)
        Image(systemName: symbol)
            .font(.system(size: glyphSize, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [fill, fill.mix(with: .black, by: 0.08, in: .device)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.28), lineWidth: 0.5)
            )
            .shadow(color: isActive ? color.opacity(0.32) : .clear, radius: 3, y: 1)
    }
}

/// Color severity for a usage value.
enum Heat {
    case normal, elevated, high

    static func forValue(_ value: Double, metric: Metric) -> Heat {
        switch metric {
        case .cpu: value >= 80 ? .high : value >= 25 ? .elevated : .normal
        case .memory: value >= Double(2 << 30) ? .high : value >= Double(512 << 20) ? .elevated : .normal
        case .network: .normal
        }
    }

    var barColor: Color {
        switch self {
        case .normal: Palette.neutralBar
        case .elevated: Palette.warningFill
        case .high: Palette.system
        }
    }

    var textColor: Color {
        switch self {
        case .normal: .primary
        case .elevated: Palette.warning
        case .high: Palette.critical
        }
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1)
    }
}

/// A fixed-width usage bar; no GeometryReader, so it stays cheap in long lists.
struct MiniBar: View {
    let fraction: Double
    let color: Color
    var track: Color = Palette.track
    var width: CGFloat = 36

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        Capsule()
            .fill(track)
            .frame(width: width, height: 4.5)
            .overlay(alignment: .leading) {
                Capsule().fill(color).frame(width: clamped > 0 ? max(width * clamped, 3) : 0, height: 4.5)
            }
    }
}

/// Segments of a whole (user + system CPU, LAN + local ports) as one thin bar.
struct SegmentedMeter: View {
    struct Segment {
        let fraction: Double
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        Canvas { context, size in
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.track))
            var x: CGFloat = 0
            for segment in segments {
                let width = size.width * CGFloat(min(max(segment.fraction, 0), 1))
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(segment.color))
                x += width
            }
        }
        .frame(height: 4)
    }
}

private struct OffscreenSnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True only during `SnapshotRenderer`'s offscreen `cacheDisplay` pass, where `GlassEffectContainer`
    /// and `.glassEffect(...)` rasterize with zero alpha. Live panels always keep this `false`.
    var rendersOffscreenSnapshot: Bool {
        get { self[OffscreenSnapshotKey.self] }
        set { self[OffscreenSnapshotKey.self] = newValue }
    }
}

/// One of the headline tiles that double as the view switcher.
struct VitalTile: View {
    let title: String
    let symbol: String
    let accentColor: Color
    let value: String
    let detail: String
    var detailColor: Color = .secondary
    let segments: [SegmentedMeter.Segment]
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.rendersOffscreenSnapshot) private var rendersOffscreenSnapshot
    @StateObject private var hover = HoverFlag()

    var body: some View {
        let highContrast = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: PanelChrome.cardCornerRadius, style: .continuous)
        let inner = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                SquircleIconBadge(symbol: symbol, color: accentColor, size: 18, symbolSize: 9.5, isActive: isSelected)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.system(size: 16.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(height: 21, alignment: .leading)
            SegmentedMeter(segments: segments)
            Text(detail)
                .font(.system(size: 10.2, weight: .medium).monospacedDigit())
                .foregroundStyle(detailColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: action) {
            if reduceTransparency || highContrast || rendersOffscreenSnapshot {
                inner
                    .background(shape.fill(isSelected ? Palette.dataPlateOpaque : (hover.isHovered ? Palette.hover : Palette.tileFill(reduceTransparency: true))))
                    .overlay(shape.strokeBorder(isSelected ? accentColor.opacity(0.65) : Palette.hairline, lineWidth: isSelected ? 1.2 : 0.75))
                    .contentShape(shape)
            } else if isSelected {
                inner
                    .background(shape.fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.78)))
                    .glassEffect(.regular.tint(accentColor.opacity(0.14)).interactive(), in: shape)
                    .overlay(shape.strokeBorder(accentColor.opacity(0.48), lineWidth: 1))
                    .contentShape(shape)
            } else {
                inner
                    .background(shape.fill(hover.isHovered ? Palette.dataPlate.opacity(0.86) : Palette.tileFill(reduceTransparency: false)))
                    .overlay(shape.strokeBorder(hover.isHovered ? Palette.border : Palette.hairline, lineWidth: 0.65))
                    .contentShape(shape)
            }
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovered = $0 }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// A small rounded label: "Admin", "Paused", "LAN".
struct Badge: View {
    let text: String
    var symbol: String?
    var foreground: Color = .secondary
    var background: Color = Palette.fill

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: 8, weight: .bold)) }
            Text(text)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, 6)
        .frame(height: 16)
        .background(Capsule().fill(background))
        .fixedSize()
    }
}

/// A shortcut key drawn as a keycap in the footer hints.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4.5)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Palette.fill))
            .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.6))
    }
}

/// A segmented control with capsule geometry and a crisp raised active pill.
struct PillSegments<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        var symbol: String?
        var symbolColor: Color?
        var isBusy = false
    }

    let options: [Option]
    let selection: Value
    var height: CGFloat = 30
    var fillsWidth = false
    var usesPlate = true
    let select: (Value) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let highContrast = contrast == .increased
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                SegmentButton(option: option, isSelected: option.value == selection, fillsWidth: fillsWidth) {
                    select(option.value)
                }
            }
        }
        .padding(2)
        .frame(height: height)
        .background(Capsule().fill(usesPlate ? Palette.cardFill(reduceTransparency: reduceTransparency, highContrast: highContrast) : Palette.surfaceMuted))
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.75))
    }

    private struct SegmentButton: View {
        let option: Option
        let isSelected: Bool
        let fillsWidth: Bool
        let action: () -> Void

        @StateObject private var hover = HoverFlag()

        var body: some View {
            Button(action: action) {
                HStack(spacing: 4) {
                    if option.isBusy {
                        ProgressView().controlSize(.mini)
                    } else if let symbol = option.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(option.symbolColor ?? (isSelected ? Color.primary : Color.secondary))
                    }
                    Text(option.title)
                }
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .padding(.horizontal, 9)
                .frame(maxWidth: fillsWidth ? .infinity : nil, maxHeight: .infinity)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Palette.raised)
                            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.6))
                    } else if hover.isHovered {
                        Capsule().fill(Palette.hover)
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hover.isHovered = $0 }
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            .accessibilityValue(option.isBusy ? "In progress" : "")
        }
    }
}

extension View {
    /// A soft drop shadow made of offset, unblurred layers to avoid offscreen blur buffers.
    func elevated(cornerRadius: CGFloat, depth: CGFloat = 1) -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius + 1, style: .continuous)
                    .fill(Color.black.opacity(0.035))
                    .padding(-1)
                    .offset(y: 2 * depth)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.05))
                    .offset(y: depth)
            }
        }
    }
}

/// Icon or compact button with subtle hover pill and press dim.
struct IconButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 7
    var backing: Color = .clear

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, cornerRadius: cornerRadius, backing: backing)
    }

    private struct StyledLabel: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let backing: Color
        @StateObject private var hover = HoverFlag()

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(hover.isHovered ? Palette.hover : backing)
                )
                .opacity(configuration.isPressed ? 0.55 : 1)
                .contentShape(Rectangle())
                .onHover { hover.isHovered = $0 }
        }
    }
}

/// Stacked area history graph, newest sample at the right edge.
struct HistoryGraph: View {
    struct Series {
        let values: [Double]
        let color: Color
    }

    /// Bottom series first; each is stacked on the ones before it.
    let series: [Series]
    let capacity: Int

    var body: some View {
        Canvas { context, size in
            for level in [0.25, 0.5, 0.75] {
                var grid = Path()
                let y = (size.height * (1 - level)).rounded() + 0.5
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(Palette.hairline), lineWidth: 1)
            }

            let count = series.map(\.values.count).min() ?? 0
            guard count > 1 else { return }
            let step = size.width / CGFloat(max(capacity - 1, 1))
            func x(_ index: Int) -> CGFloat { size.width - CGFloat(count - 1 - index) * step }
            func y(_ value: Double) -> CGFloat { size.height * (1 - CGFloat(min(max(value, 0), 1))) }

            var baseline = [Double](repeating: 0, count: count)
            for item in series {
                let values = item.values.suffix(count)
                let top = zip(baseline, values).map { $0 + $1 }

                var area = Path()
                area.move(to: CGPoint(x: x(0), y: y(baseline[0])))
                for index in 0..<count { area.addLine(to: CGPoint(x: x(index), y: y(top[index]))) }
                for index in (0..<count).reversed() { area.addLine(to: CGPoint(x: x(index), y: y(baseline[index]))) }
                area.closeSubpath()
                let gradient = Gradient(colors: [item.color.opacity(0.38), item.color.opacity(0.06)])
                context.fill(
                    area,
                    with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
                )

                var line = Path()
                line.move(to: CGPoint(x: x(0), y: y(top[0])))
                for index in 1..<count { line.addLine(to: CGPoint(x: x(index), y: y(top[index]))) }
                context.stroke(line, with: .color(item.color), lineWidth: 1.5)
                baseline = top
            }
        }
        .background(Palette.surfaceMuted)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Capsule push button; `prominent` fills solidly with `tint`, `soft` uses a translucent tinted pill.
struct FlatButtonStyle: ButtonStyle {
    var tint: Color = .primary
    var prominent = false
    var soft = false

    static func forceQuit(confirming: Bool) -> Self {
        confirming ? Self(tint: Palette.destructiveFill, prominent: true) : Self(tint: Palette.critical, soft: true)
    }

    var foreground: Color {
        if prominent { return .white }
        return soft ? Palette.tintedLabel(tint) : tint
    }

    func fill(hovered: Bool, pressed: Bool) -> Color {
        if prominent {
            if pressed { return tint.mix(with: .black, by: 0.12, in: .device) }
            return hovered ? tint.mix(with: .white, by: 0.08, in: .device) : tint
        }
        if soft {
            return Palette.tintedFill(tint, strength: pressed ? 0.25 : hovered ? 0.22 : 0.14)
        }
        return hovered ? Palette.hover : Palette.fill
    }

    private var stroke: Color {
        if prominent { return .clear }
        return soft ? tint.opacity(0.32) : Palette.border
    }

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, style: self)
    }

    private struct StyledLabel: View {
        let configuration: Configuration
        let style: FlatButtonStyle
        @StateObject private var hover = HoverFlag()

        var body: some View {
            let tinted = style.prominent || style.soft
            configuration.label
                .font(.system(size: 12, weight: tinted ? .semibold : .medium))
                .foregroundStyle(style.foreground)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(style.fill(hovered: hover.isHovered, pressed: configuration.isPressed)))
                .overlay(Capsule().strokeBorder(style.stroke, lineWidth: 0.75))
                .opacity(!tinted && configuration.isPressed ? 0.74 : 1)
                .contentShape(Capsule())
                .onHover { hover.isHovered = $0 }
        }
    }
}

/// The panel's outline; matches `NSGlassEffectView.cornerRadius` for clean concentric geometry.
enum PanelChrome {
    static let width: CGFloat = 448
    static let height: CGFloat = 648
    static let size = CGSize(width: width, height: height)
    static let cornerRadius: CGFloat = 18
    static let cardCornerRadius: CGFloat = 12
    static let inspectorCornerRadius: CGFloat = 14
    static let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
}

/// Reports whether the hosting window is on screen. The panel keeps its content alive between
/// openings, so onAppear/onDisappear can't be relied on to pause sampling.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.onChange = onChange
    }

    final class VisibilityView: NSView {
        var onChange: ((Bool) -> Void)?
        private var lastReported: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return report(false) }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowChanged(_:)), name: name, object: window)
            }
            windowChanged(nil)
        }

        @objc private func windowChanged(_ notification: Notification?) {
            guard let window, notification?.name != NSWindow.willCloseNotification else { return report(false) }
            report(window.isVisible && window.occlusionState.contains(.visible))
        }

        private func report(_ visible: Bool) {
            guard visible != lastReported else { return }
            lastReported = visible
            onChange?(visible)
        }
    }
}
