import AppKit
import DobbyCore
import SwiftUI
import Testing
@testable import Dobby

@MainActor
@Suite struct ControlContrastTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func tintedButtonsKeepTextReadableDuringInteraction(_ scheme: ColorScheme) {
        let styles: [FlatButtonStyle] = [
            .forceQuit(confirming: false),
            .forceQuit(confirming: true),
            .init(tint: Palette.ports, soft: true),
            .init(tint: Palette.selection, prominent: true),
        ]
        for style in styles {
            for (hovered, pressed) in [(false, false), (true, false), (true, true)] {
                let fill = style.fill(hovered: hovered, pressed: pressed)
                #expect(contrast(style.foreground, fill, scheme) >= 4.5)
            }
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func settingsAndPortLabelsMeetTextContrast(_ scheme: ColorScheme) {
        for tint in [Palette.user, Palette.memory, Palette.ports, Palette.networkUp] {
            #expect(contrast(Palette.tintedLabel(tint), Palette.tintedFill(tint), scheme) >= 4.5)
        }
        #expect(contrast(.white, Palette.selectedPill, scheme) >= 4.5)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func whiteSymbolsMeetContrastAtBrightestEndOfBadgeGradient(_ scheme: ColorScheme) {
        for tint in [Palette.user, Palette.memory, Palette.ports, Palette.networkUp, Palette.warningFill, Palette.system] {
            #expect(contrast(.white, Palette.badgeFill(tint, scheme: scheme), scheme) >= 3)
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func readingSurfacesAndSelectedRowsHaveReadableText(_ scheme: ColorScheme) {
        for color in [Palette.sectionLabel, Palette.warning, Palette.critical, Palette.memory] {
            #expect(contrast(color, Palette.cardFill(reduceTransparency: true), scheme) >= 4.5)
        }
        #expect(contrast(Palette.sectionLabel, Palette.chromeFill(opaque: true), scheme) >= 4.5)
        let selected = RowState(isSelected: true, isProtected: false)
        #expect(contrast(selected.primary, Palette.selection, scheme) >= 4.5)
        #expect(contrast(selected.secondary, Palette.selection, scheme) >= 4.5)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func accessibleSurfacesDoNotDependOnDesktopColors(_ scheme: ColorScheme) {
        var env = EnvironmentValues()
        env.colorScheme = scheme
        let normal = Palette.cardFill(reduceTransparency: false)
        let reduced = Palette.cardFill(reduceTransparency: true)
        let increased = Palette.cardFill(reduceTransparency: false, highContrast: true)
        #expect(normal.resolve(in: env).opacity < 1)
        #expect(reduced.resolve(in: env).opacity == 1)
        #expect(increased.resolve(in: env).opacity == 1)
        #expect(Palette.chromeFill(opaque: true).resolve(in: env).opacity == 1)
    }

    @Test func usageAndRateColumnsFitSingleLineSamples() {
        let samples = [UsageFormat.bytes(1_054_343_168), UsageFormat.bytes(128 << 30), UsageFormat.percent(3200)]
        for sample in samples {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            #expect((sample as NSString).size(withAttributes: [.font: font]).width <= Column.value)
        }
        let rate = UsageFormat.rate(1_073_741_823)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        #expect((rate as NSString).size(withAttributes: [.font: font]).width <= Column.network)
    }

    private func contrast(_ foreground: Color, _ background: Color, _ scheme: ColorScheme) -> Double {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        func luminance(_ color: Color) -> Double {
            let rgb = color.resolve(in: environment)
            #expect(rgb.opacity == 1)
            return 0.2126 * Double(rgb.linearRed) + 0.7152 * Double(rgb.linearGreen) + 0.0722 * Double(rgb.linearBlue)
        }
        let a = luminance(foreground)
        let b = luminance(background)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
