import SwiftUI
import Testing
@testable import NamusKitUI

struct ButtonColorsTests {
    @Test("A destructive role draws any button in danger; other roles keep the style's tone", arguments: Tone.allCases)
    func roleTone(tone: Tone) {
        #expect(ButtonColors.tone(tone, role: .destructive) == .danger)
        #expect(ButtonColors.tone(tone, role: .cancel) == tone)
        #expect(ButtonColors.tone(tone, role: nil) == tone)
    }

    /// `.buttonStyle(.primary)` with a destructive role replaces a separate destructive style: same colours, and the
    /// role is there for menus, alerts and swipe actions to read.
    @Test("A destructive role draws a primary button exactly as the danger tone does", arguments: Appearance.allCases)
    func destructiveRoleIsTheDangerTone(appearance: Appearance) {
        let palette = Theme.standard.palette(for: appearance)
        let byRole = ButtonColors.colors(
            .prominent, tone: ButtonColors.tone(.accent, role: .destructive), isEnabled: true, in: palette
        )
        let byTone = ButtonColors.colors(.prominent, tone: .danger, isEnabled: true, in: palette)
        #expect(byRole.fill == byTone.fill)
        #expect(byRole.label == byTone.label)
    }

    @Test("A prominent button is the tone's fill and content, a tinted one its surface and text, a borderless one text")
    func emphasis() {
        let palette = Theme.standard.palette(for: .light)
        let prominent = ButtonColors.colors(.prominent, tone: .success, isEnabled: true, in: palette)
        #expect(prominent.fill == palette.success.fill)
        #expect(prominent.label == palette.success.onFill)
        let tinted = ButtonColors.colors(.tinted, tone: .success, isEnabled: true, in: palette)
        #expect(tinted.fill == palette.success.surface)
        #expect(tinted.label == palette.success.text)
        let borderless = ButtonColors.colors(.borderless, tone: .success, isEnabled: true, in: palette)
        #expect(borderless.fill == nil)
        #expect(borderless.label == palette.success.text)
    }

    @Test("A disabled button is neutral, whatever its tone", arguments: Tone.allCases)
    func disabled(tone: Tone) {
        let palette = Theme.standard.palette(for: .dark)
        for emphasis in ButtonEmphasis.allCases {
            let colors = ButtonColors.colors(emphasis, tone: tone, isEnabled: false, in: palette)
            #expect(colors.fill == (emphasis == .borderless ? nil : palette.fill))
            #expect(colors.label == palette.secondaryText)
        }
    }

    /// A borderless button has no fill of its own, so its label must read on whatever surface it sits on.
    @Test("Every button's label reads on its fill, or on every surface without one", arguments: Appearance.allCases)
    func labelsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for accent in [0x007AFF, 0xFFD60A, 0x84CC16, 0xFFFFFF, 0x000000] as [SRGBColor] {
            let palette = Theme(brand: Brand(accent: accent)).palette(for: appearance)
            let surfaces = [
                palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface, palette.fill
            ]
            for tone in Tone.allCases {
                for emphasis in ButtonEmphasis.allCases {
                    for isEnabled in [true, false] {
                        let colors = ButtonColors.colors(emphasis, tone: tone, isEnabled: isEnabled, in: palette)
                        for background in colors.fill.map({ [$0] }) ?? surfaces {
                            let ratio = colors.label.contrastRatio(with: background)
                            let button = "\(accent) \(tone), \(emphasis), enabled: \(isEnabled), on \(background)"
                            #expect(requirement.isMet(by: ratio), "\(button): \(ratio)")
                        }
                    }
                }
            }
        }
    }
}

struct ButtonMetricsTests {
    static let sizes: [ControlSize] = [.mini, .small, .regular, .large, .extraLarge]

    @Test("Padding grows with the control size")
    func paddingGrows() {
        let metrics = Self.sizes.map(ButtonMetrics.init)
        for (smaller, larger) in zip(metrics, metrics.dropFirst()) {
            #expect(smaller.vertical < larger.vertical)
            #expect(smaller.horizontal <= larger.horizontal)
        }
    }

    @Test("Labels use text styles, so they follow Dynamic Type", arguments: zip(ButtonMetricsTests.sizes, [
        .caption, .subheadline, .body, .body, .title3
    ] as [Font.TextStyle]))
    func textStyles(size: ControlSize, style: Font.TextStyle) {
        #expect(ButtonMetrics(size).textStyle == style)
    }

    @Test("A pressed button settles a little, but not with Reduce Motion")
    func pressScale() {
        #expect(ButtonPress.scale(isPressed: true, reduceMotion: false) == ButtonPress.scale)
        #expect(ButtonPress.scale(isPressed: true, reduceMotion: true) == 1)
        #expect(ButtonPress.scale(isPressed: false, reduceMotion: false) == 1)
        #expect(ButtonPress.scale < 1)
    }
}

struct IconButtonTests {
    @Test("The circle grows with the control size")
    func diameters() {
        let diameters = ButtonMetricsTests.sizes.map(IconButtonMetrics.diameter)
        #expect(diameters == [24, 30, 36, 44, 52])
    }

    @Test("The symbol fills a little under half the circle", arguments: [24, 36, 44, 88] as [CGFloat])
    func symbolSize(diameter: CGFloat) {
        let size = IconButtonMetrics.symbolSize(forDiameter: diameter)
        #expect(size > diameter * 0.4)
        #expect(size < diameter * 0.5)
    }

    @Test("With Dynamic Type the circle grows with the text, to at most twice its size, and never shrinks", arguments: [
        (0.8, 36), (1, 36), (1.25, 45), (1.5, 54), (2, 72), (3.5, 72)
    ] as [(CGFloat, CGFloat)])
    func growsWithText(textScale: CGFloat, diameter: CGFloat) {
        #expect(IconButtonMetrics.diameter(.regular, textScale: textScale) == diameter)
    }

    @Test("Styles take the button styles' words: in the accent, or on regular glass, unless told otherwise")
    func styles() {
        #expect(IconButton.Style.borderless == .borderless(.accent))
        #expect(IconButton.Style.primary == .primary(.accent))
        #expect(IconButton.Style.secondary == .secondary(.accent))
        #expect(IconButton.Style.glassSurface == .glassSurface(.regular))
        #expect(IconButton.Style.glassSurface != .glassSurface(.clear))
        #expect(IconButton.Style.primary != .primary(.danger))
        #expect(IconButton.Style.borderless != .primary)
        #expect(IconButton.Style.primary != .secondary)
    }

    @Test("Each style carries the tone it's drawn in, so no tone is set and then ignored")
    func stylesCarryTheirTone() {
        #expect(IconButton.Style.borderless(.warning).kind == .solid(.borderless, .warning))
        #expect(IconButton.Style.primary(.success).kind == .solid(.prominent, .success))
        #expect(IconButton.Style.secondary(.danger).kind == .solid(.tinted, .danger))
        #expect(IconButton.Style.glassSurface(.clear.tinted(.danger)).kind == .glassSurface(.clear.tinted(.danger)))
    }
}
