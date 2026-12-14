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
        let palette = Theme.glass.palette(for: appearance)
        let byRole = ButtonColors.colors(
            .prominent, tone: ButtonColors.tone(.accent, role: .destructive), isEnabled: true, in: palette
        )
        let byTone = ButtonColors.colors(.prominent, tone: .danger, isEnabled: true, in: palette)
        #expect(byRole.fill == byTone.fill)
        #expect(byRole.label == byTone.label)
    }

    @Test("A prominent button is the tone's fill and content, a tinted one its surface and text, a borderless one text")
    func emphasis() {
        let palette = Theme.glass.palette(for: .light)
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
        let palette = Theme.glass.palette(for: .dark)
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

    @Test("Padding grows with the control size, at every density", arguments: Theme.Density.allCases)
    func paddingGrows(density: Theme.Density) {
        let metrics = Self.sizes.map { ButtonMetrics($0, sizes: Theme.Sizes.standard.scaled(for: density)) }
        for (smaller, larger) in zip(metrics, metrics.dropFirst()) {
            #expect(smaller.padding.vertical < larger.padding.vertical)
            #expect(smaller.padding.horizontal <= larger.padding.horizontal)
        }
    }

    @Test("At the regular density, buttons keep their padding", arguments: zip(ButtonMetricsTests.sizes, [
        Theme.ControlPadding(vertical: 4, horizontal: 8),
        Theme.ControlPadding(vertical: 6, horizontal: 12),
        Theme.ControlPadding(vertical: 10, horizontal: 16),
        Theme.ControlPadding(vertical: 14, horizontal: 20),
        Theme.ControlPadding(vertical: 18, horizontal: 24)
    ]))
    func regularPadding(size: ControlSize, padding: Theme.ControlPadding) {
        #expect(ButtonMetrics(size, sizes: .standard).padding == padding)
        #expect(ButtonMetrics(size, sizes: Theme.Sizes.standard.scaled(for: .regular)).padding == padding)
    }

    @Test("A round button pads its sides as its top, so it stays round")
    func roundButtons() {
        let metrics = ButtonMetrics(.regular, sizes: .standard)
        #expect(metrics.horizontalPadding(in: .circle) == metrics.padding.vertical)
        #expect(metrics.horizontalPadding(in: .capsule) == metrics.padding.horizontal)
    }

    @Test("Labels use text styles, so they follow Dynamic Type", arguments: zip(ButtonMetricsTests.sizes, [
        .caption, .subheadline, .body, .body, .title3
    ] as [Font.TextStyle]))
    func textStyles(size: ControlSize, style: Font.TextStyle) {
        #expect(ButtonMetrics(size, sizes: Theme.Sizes.standard.scaled(for: .compact)).textStyle == style)
    }

    @Test("A pressed button settles to the theme's pressed scale, but not while motion is reduced")
    func pressScale() {
        let standard = ResolvedTheme(theme: .glass, settings: .standard)
        #expect(standard.pressedScale(isPressed: true) == Theme.Opacities.standard.pressedScale)
        #expect(standard.pressedScale(isPressed: false) == 1)
        // A control that doesn't settle, such as one on Liquid Glass, keeps its size while pressed.
        #expect(standard.pressedScale(isPressed: true, settles: false) == 1)
        let reduced = ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(reduced.pressedScale(isPressed: true) == 1)
        #expect(ResolvedTheme(theme: .highContrast, settings: .standard).pressedScale(isPressed: true) == 1)
        #expect(Theme.Opacities.standard.pressedScale < 1)
    }

    @Test("Without a shape of their own, buttons take the theme's: capsules or rounded rectangles")
    func themeShape() {
        #expect(Theme.Corners.rounded.button == .capsule)
        #expect(Theme.Corners.sharp.button == .roundedRectangle(radius: Theme.Corners.sharp.medium))
    }
}

@MainActor
struct ButtonAccessibilityTests {
    @Test("A button's label is read as the system reads it, and takes taps over Apple's minimum area")
    func labelAccessibility() {
        let label = ButtonChromeLook.labelAccessibility
        #expect(label.label == .own)
        #expect(label.traits == [])
        #expect(!label.isHidden)
        #expect(label.minimumHitSide == HitArea.minimumSize)
    }
}
