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

    @Test("A filled button is the tone's fill and content; a tinted one its surface and text")
    func emphasis() {
        let palette = Theme.standard.palette(for: .light)
        let filled = ButtonColors.colors(isProminent: true, tone: .success, isEnabled: true, in: palette)
        #expect(filled.fill == palette.success.fill)
        #expect(filled.label == palette.success.onFill)
        let tinted = ButtonColors.colors(isProminent: false, tone: .success, isEnabled: true, in: palette)
        #expect(tinted.fill == palette.success.surface)
        #expect(tinted.label == palette.success.text)
    }

    @Test("On glass, a destructive role turns tinted glass to danger and leaves untinted glass clear")
    func glassRole() {
        #expect(ButtonColors.glass(.regular.tinted(), role: .destructive).tint == .danger)
        #expect(ButtonColors.glass(.clear.tinted(.success), role: .destructive).tint == .danger)
        #expect(ButtonColors.glass(.regular, role: .destructive).tint == nil)
        #expect(ButtonColors.glass(.regular.tinted(.success), role: .cancel).tint == .success)
        #expect(ButtonColors.glass(.clear, role: nil) == .clear)
    }

    @Test("A disabled button is neutral, whatever its tone", arguments: Tone.allCases)
    func disabled(tone: Tone) {
        let palette = Theme.standard.palette(for: .dark)
        for isProminent in [true, false] {
            let colors = ButtonColors.colors(isProminent: isProminent, tone: tone, isEnabled: false, in: palette)
            #expect(colors.fill == palette.fill)
            #expect(colors.label == palette.secondaryText)
        }
    }

    @Test("Every button's label reads on its fill, in every appearance", arguments: Appearance.allCases)
    func labelsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for accent in [0x007AFF, 0xFFD60A, 0x84CC16, 0xFFFFFF, 0x000000] as [SRGBColor] {
            let palette = Theme(brand: Brand(accent: accent)).palette(for: appearance)
            for tone in Tone.allCases {
                for isProminent in [true, false] {
                    for isEnabled in [true, false] {
                        let colors = ButtonColors.colors(
                            isProminent: isProminent, tone: tone, isEnabled: isEnabled, in: palette
                        )
                        let ratio = colors.label.contrastRatio(with: colors.fill)
                        let button = "\(accent) \(tone), prominent: \(isProminent), enabled: \(isEnabled)"
                        #expect(requirement.isMet(by: ratio), "\(button): \(ratio)")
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

    @Test("With Dynamic Type the circle grows to at most twice its size")
    func growthCap() {
        #expect(IconButtonMetrics.maximumGrowth == 2)
    }

    @Test("Variants are values: glass is regular glass unless another style is given")
    func variants() {
        #expect(IconButton.Variant.glass == .glass(.regular))
        #expect(IconButton.Variant.glass != .glass(.clear))
        #expect(IconButton.Variant.plain != .primary)
        #expect(IconButton.Variant.primary != .secondary)
    }
}
