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
