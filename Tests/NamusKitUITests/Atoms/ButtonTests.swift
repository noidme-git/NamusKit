import NamusKitCore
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

    /// Liquid Glass answers a press itself; any other floating surface settles as a solid button does.
    @Test("A floating button settles unless its surface is drawn as Liquid Glass", arguments: Theme.Family.allCases)
    func floatingSettles(family: Theme.Family) {
        let standard = ResolvedTheme(theme: family.theme, settings: .standard)
        let reduced = ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(reducesTransparency: true))
        for backdrop in FloatingButtonStyle.Backdrop.allCases {
            let isGlass = if case .glass = family.theme.surfaces[backdrop.role] { true } else { false }
            #expect(standard.drawsGlass(for: backdrop.role) == isGlass, "\(family): \(backdrop)")
            #expect(reduced.drawsGlass(for: backdrop.role) == false, "\(family): \(backdrop)")
        }
    }

    @Test("Without a shape of their own, buttons take the theme's: capsules or rounded rectangles")
    func themeShape() {
        #expect(Theme.Corners.rounded.button == .capsule)
        #expect(Theme.Corners.sharp.button == .roundedRectangle(radius: Theme.Corners.sharp.medium))
    }
}

struct IconButtonTests {
    @Test("An icon button is a circle where the theme's controls are capsules, else the medium corners, as buttons are")
    func shape() {
        #expect(Theme.Corners.rounded.squareControl == .circle)
        #expect(Theme.Corners.round.squareControl == .circle)
        let sharp = Theme.Corners.sharp
        #expect(sharp.squareControl == .roundedRectangle(radius: sharp.medium))
        #expect(sharp.button == .roundedRectangle(radius: sharp.medium))
        #expect(Theme.solid.corners.squareControl != .circle && Theme.outlined.corners.squareControl != .circle)
    }

    /// The metrics of an icon button of `size` in `theme`, at `density`, with text at `textScale` times its size.
    static func metrics(
        _ size: ControlSize,
        density: Theme.Density = .regular,
        textScale: CGFloat = 1,
        tokens: IconButtonTokens = IconButtonTokens()
    ) -> IconButtonMetrics {
        let theme = ResolvedTheme(theme: Theme(density: density), settings: .standard)
        return IconButtonMetrics(tokens, size: size, in: theme, textScale: textScale)
    }

    @Test("At the regular density, the button grows with the control size")
    func diameters() {
        let diameters = ButtonMetricsTests.sizes.map { Self.metrics($0).diameter }
        #expect(diameters == [24, 30, 36, 44, 52])
    }

    @Test("Denser themes draw smaller buttons, and each still grows with the control size")
    func diametersByDensity() {
        for size in ButtonMetricsTests.sizes {
            let compact = Self.metrics(size, density: .compact).diameter
            let regular = Self.metrics(size, density: .regular).diameter
            let comfortable = Self.metrics(size, density: .comfortable).diameter
            #expect(compact < regular && regular < comfortable, "\(size)")
        }
        for density in Theme.Density.allCases {
            let diameters = ButtonMetricsTests.sizes.map { Self.metrics($0, density: density).diameter }
            #expect(diameters == diameters.sorted() && Set(diameters).count == diameters.count, "\(density)")
        }
    }

    @Test("The symbol fills a little under half the button, in whole points, in the label role's weight",
          arguments: ButtonMetricsTests.sizes)
    func symbolSize(size: ControlSize) throws {
        let metrics = Self.metrics(size)
        let symbol = try #require(metrics.symbol.pointSize)
        #expect(symbol == (metrics.diameter * IconButtonMetrics.symbolScale).rounded())
        #expect(symbol > metrics.diameter * 0.4)
        #expect(symbol < metrics.diameter * 0.5)
        #expect(metrics.symbol.role == .label && metrics.symbol.coloring == .inherited)
    }

    @Test("With Dynamic Type the button grows with the text, to at most twice its size, and never shrinks", arguments: [
        (0.8, 36), (1, 36), (1.25, 45), (1.5, 54), (2, 72), (3.5, 72)
    ] as [(CGFloat, CGFloat)])
    func growsWithText(textScale: CGFloat, diameter: CGFloat) {
        #expect(Self.metrics(.regular, textScale: textScale).diameter == diameter)
    }

    @Test("Styles take the button styles' words: in the accent, or on the floating surface, unless told otherwise")
    func styles() {
        #expect(IconButton.Style.borderless == .borderless(.accent))
        #expect(IconButton.Style.primary == .primary(.accent))
        #expect(IconButton.Style.secondary == .secondary(.accent))
        #expect(IconButton.Style.floating == .floating())
        #expect(IconButton.Style.floating == .floating(over: .content, tint: nil))
        #expect(IconButton.Style.floating != .floating(over: .media))
        #expect(IconButton.Style.floating != .floating(tint: .accent))
        #expect(IconButton.Style.primary != .primary(.danger))
        #expect(IconButton.Style.borderless != .primary)
        #expect(IconButton.Style.primary != .secondary)
    }

    @Test("Each style carries the tone and backdrop it's drawn with, so nothing is set and then ignored")
    func stylesCarryTheirTone() {
        #expect(IconButton.Style.borderless(.warning).kind == .solid(.borderless, .warning))
        #expect(IconButton.Style.primary(.success).kind == .solid(.prominent, .success))
        #expect(IconButton.Style.secondary(.danger).kind == .solid(.tinted, .danger))
        #expect(IconButton.Style.floating(over: .media, tint: .danger).kind == .floating(.media, tint: .danger))
    }

    @Test("A floating button sits on the floating-control surface, or over media on the media one")
    func backdrops() {
        #expect(FloatingButtonStyle.Backdrop.content.role == .floatingControl)
        #expect(FloatingButtonStyle.Backdrop.media.role == .overlayOnMedia)
    }

    @Test("A tap is written at info with the button's style and role, never its name or symbol, and then acts")
    @MainActor
    func tapLogs() {
        let taps = [
            Tap(style: .borderless, role: nil, message: "tapped style=borderless role=none"),
            Tap(style: .primary(.danger), role: .destructive, message: "tapped style=primary role=destructive"),
            Tap(style: .secondary, role: .cancel, message: "tapped style=secondary role=cancel"),
            Tap(style: .floating, role: .confirm, message: "tapped style=floating role=confirm"),
            Tap(
                style: .floating(over: .media, tint: .accent),
                role: .close,
                message: "tapped style=floatingOverMedia role=close"
            )
        ]
        for tap in taps {
            let sink = InMemoryLogSink()
            let counter = TapCounter()
            let button = IconButton(LogCoverageTests.appText, systemImage: "trash", style: tap.style, role: tap.role) {
                counter.taps += 1
            }
            button.tap(log: Log(category: "app", sink: sink, minimumLevel: .debug))
            #expect(sink.entries.map(\.message) == [tap.message])
            #expect(sink.entries.map(\.level) == [.info])
            #expect(sink.entries.map(\.category) == ["ui.icon-button"])
            #expect(counter.taps == 1)
        }
    }
}

/// An icon button's style and role, and the entry a tap on it must write.
private struct Tap {
    let style: IconButton.Style
    let role: ButtonRole?
    let message: String
}

/// Counts the taps a button's action receives.
@MainActor
private final class TapCounter {
    var taps = 0
}

@MainActor
struct IconButtonTitleTests {
    @Test("A button named by a Text runs its action and writes its tap as any other, never its name")
    func textTitle() {
        let sink = InMemoryLogSink()
        var taps = 0
        let button = IconButton(Text(verbatim: "Kq3 Close"), systemImage: "xmark", style: .borderless(.warning)) {
            taps += 1
        }
        button.tap(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(taps == 1)
        #expect(sink.entries.map(\.message) == ["tapped style=borderless role=none"])
    }
}

@MainActor
struct ButtonAccessibilityTests {
    @Test("VoiceOver and Voice Control know an icon button by its name, from each way of giving one")
    func iconButtonName() {
        // Each way of naming it, with the name VoiceOver reads.
        let buttons = [
            (IconButton("Share", systemImage: "square.and.arrow.up") {}, Text("Share")),
            (
                IconButton(LocalizedStringResource("Share"), systemImage: "square.and.arrow.up") {},
                Text(LocalizedStringResource("Share"))
            ),
            (IconButton(String("Share"), systemImage: "square.and.arrow.up") {}, Text(String("Share"))),
            (
                IconButton(Text(verbatim: "Share"), systemImage: "square.and.arrow.up", style: .floating) {},
                Text(verbatim: "Share")
            )
        ]
        for (button, name) in buttons {
            #expect(button.accessibility.label == .words(.given(name)))
            #expect(!button.accessibility.isHidden)
        }
    }

    @Test("A button's label is read as the system reads it, and takes taps over Apple's minimum area")
    func labelAccessibility() {
        let label = ButtonChromeLook.labelAccessibility
        #expect(label.label == .own)
        #expect(label.traits == [])
        #expect(!label.isHidden)
        #expect(label.minimumHitSide == HitArea.minimumSize)
    }

    /// The tap area was a value the tests built, so a chrome that stopped applying it failed nothing.
    @Test("The solid, floating, icon and mark buttons, as drawn, each give their label the kit button's tap area")
    func styledButtons() {
        func label() -> Text {
            Text(verbatim: "Continue")
        }
        let drawn = [
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.primary)),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.secondary)),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(.floating)),
            AppliedAccessibilityReading.values(in: IconButton("Share", systemImage: "square.and.arrow.up") {}),
            AppliedAccessibilityReading.values(
                in: IconButton("Share", systemImage: "square.and.arrow.up", style: .floating) {}
            ),
            AppliedAccessibilityReading.values(in: Button {} label: { label() }.buttonStyle(MarkButtonStyle()))
        ]
        for (index, values) in drawn.enumerated() {
            #expect(values.contains(ButtonChromeLook.labelAccessibility), "button \(index)")
        }
    }
}
