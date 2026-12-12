import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme picker: its words, what choosing writes, the samples drawn in each family, and its tokens.
@MainActor
struct ThemePickerTests {
    @Test("Each family and appearance has its name in the kit's words")
    func names() {
        let families = Theme.Family.allCases.map { String(localized: ThemePickerLook.name(of: $0)) }
        #expect(families == ["Glass", "Solid", "Elevated", "Outlined", "Immersive", "High contrast"])
        let modes = ThemePicker.AppearanceMode.allCases.map { String(localized: ThemePickerLook.name(of: $0)) }
        #expect(modes == ["System", "Light", "Dark"])
        #expect(String(localized: ThemePickerLook.appearanceName) == "Appearance")
    }

    @Test("An appearance follows the system, or forces light or dark")
    func colorSchemes() {
        #expect(ThemePicker.AppearanceMode.system.colorScheme == nil)
        #expect(ThemePicker.AppearanceMode.light.colorScheme == .light)
        #expect(ThemePicker.AppearanceMode.dark.colorScheme == .dark)
    }

    @Test("The row is a Theme group; each sample a button read by its family's name, Selected when chosen")
    func words() {
        let row = AccessibilityWords(ThemePickerLook.familiesAccessibility)
        #expect(ThemePickerLook.familiesAccessibility.element == .container)
        #expect(row.label == "Theme")
        let chosen = ThemePickerLook.choiceAccessibility(.highContrast, isSelected: true)
        #expect(chosen.element == .ignoringParts, "the sample's own words are left out")
        #expect(AccessibilityWords(chosen).label == "High contrast")
        #expect(AccessibilityWords(chosen).inputLabels == ["High contrast"], "Voice Control answers to the name")
        #expect(chosen.traits.contains(.isSelected))
        #expect(ThemePickerLook.choiceAccessibility(.glass, isSelected: false).traits.contains(.isSelected) == false)
    }

    @Test("Drawn, it offers every family it's given, each with the chrome that draws the focus ring")
    func drawn() {
        let picker = ThemePicker(
            families: [.glass, .solid, .highContrast],
            selection: .constant(.solid),
            appearance: .constant(.system)
        )
        let applied = AppliedAccessibilityReading.values(in: picker.frame(width: 340))
        #expect(applied.contains(ThemePickerLook.familiesAccessibility))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.glass, isSelected: false)))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.solid, isSelected: true)))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.highContrast, isSelected: false)))
        #expect(applied.contains(ThemePickerLook.choiceAccessibility(.outlined, isSelected: false)) == false)
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 3)
    }

    @Test("A family the app gives twice is offered once, so no two samples share an identity")
    func repeatedFamilies() {
        let picker = ThemePicker(
            families: [.glass, .solid, .glass],
            selection: .constant(.solid),
            appearance: .constant(.system)
        )
        let applied = AppliedAccessibilityReading.values(in: picker.frame(width: 340))
        let glass = applied.filter { $0 == ThemePickerLook.choiceAccessibility(.glass, isSelected: false) }
        #expect(glass.count == 1)
        #expect(applied.filter { $0 == ThemePickerLook.choiceAccessibility(.solid, isSelected: true) }.count == 1)
    }

    @Test("Choosing a family or an appearance is written at info by its name, then set")
    func choosing() {
        let log = ComponentLog()
        let events = ThemePickerEvents(log: log.log)
        let family = HeldValue(Theme.Family.glass)
        ThemePickerLook.choose(.immersive, selection: family.binding, events: events)
        #expect(family.value == .immersive)
        let appearance = HeldValue(ThemePicker.AppearanceMode.system)
        ThemePickerLook.appearanceBinding(appearance.binding, events: events).wrappedValue = .light
        #expect(appearance.value == .light)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen family=immersive"),
            LogCoverageTests.Written(.info, "appearanceChosen mode=light")
        ])
    }

    /// Each sample is drawn in its family's theme: installing those would write a theme change for each.
    @Test("Drawing the samples of every family installs none of them: the log has no theme change")
    func samplesInstallNoTheme() {
        let log = ComponentLog()
        let stage = Stage(
            ThemePicker(selection: .constant(.glass), appearance: .constant(.system))
                .frame(width: 340)
                .log(log.log)
        )
        stage.show(
            ThemePicker(selection: .constant(.outlined), appearance: .constant(.dark))
                .frame(width: 340)
                .log(log.log)
        )
        #expect(log.sink.entries.allSatisfy { $0.category != ThemeEvents.category })
    }

    @Test(
        "It draws inside its frame in both directions, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = ThemePicker(selection: .constant(family), appearance: .constant(.system))
        try ComponentDirection.expectDraws(picker, width: 340, height: 360, family: family, direction: direction)
    }

    /// The glass sample's outgoing bubble is in the accent's quiet colour, which the outlined sample, whose bubbles
    /// have no fill, doesn't draw; the chosen family's selection mark, under the outlined sample, is filled in the
    /// picker's own accent.
    @Test(
        "The families' samples follow their order from the leading edge, mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func samplesRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = ThemePicker(
            families: [.glass, .outlined],
            selection: .constant(.outlined),
            appearance: .constant(.system)
        )
        .frame(width: 340)
        let glassBubble = Theme.Family.glass.theme.palette(for: .light)[.accent].surface
        let chosenMark = family.theme.palette(for: .light)[.accent].text
        try ComponentDirection.expect(glassBubble, before: chosenMark, in: picker, family: family, direction: direction)
    }

    @Test(
        "It draws inside its frame on a narrow phone, at the largest text size too",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        let picker = ThemePicker(selection: .constant(.highContrast), appearance: .constant(.system))
        try ComponentScripts.expectInside(picker, textSize: textSize, width: ComponentScripts.narrowWidth)
    }

    @Test(
        "In Hindi, Tamil or Telugu the families' names draw inside a narrow phone, at the largest size too",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let picker = ThemePicker(selection: .constant(.highContrast), appearance: .constant(.system))
        try ComponentScripts.expectInside(
            picker,
            textSize: textSize,
            locale: Locale(identifier: sample.language),
            width: ComponentScripts.narrowWidth
        )
    }

    /// Six samples in a column are drawn several times taller than one; in a row, about as tall as the tallest.
    @Test("At the accessibility sizes the samples stack in one column; below them they share a row")
    func stacksAtAccessibilitySizes() throws {
        func height(_ families: [Theme.Family], _ textSize: DynamicTypeSize) throws -> Int {
            let picker = ThemePicker(families: families, selection: .constant(.glass), appearance: .constant(.system))
                .frame(width: ComponentScripts.narrowWidth)
                .environment(\.dynamicTypeSize, textSize)
            return try ComponentDirection.draw(picker, in: .solid, direction: .leftToRight).height
        }
        let all = Theme.Family.allCases
        #expect(try height(all, .accessibility1) > 3 * height([.glass], .accessibility1))
        #expect(try height(all, .large) < 2 * height([.glass], .large), "a roomier family's sample is a little taller")
    }

    @Test("Each family's theme is built once for a brand, and again only for another brand")
    func samplesBuildOnce() {
        var built: [Theme.Family] = []
        let samples = ThemeSamples { family, brand in
            built.append(family)
            return family.theme(brand: brand)
        }
        let first = samples.theme(of: .outlined, brand: .standard)
        let again = samples.theme(of: .outlined, brand: .standard)
        #expect(first == again)
        #expect(first == Theme.Family.outlined.theme(brand: .standard))
        _ = samples.theme(of: .glass, brand: .standard)
        #expect(built == [.outlined, .glass])
        _ = samples.theme(of: .outlined, brand: Brand(accent: 0x00AA55))
        #expect(built == [.outlined, .glass, .outlined], "another brand's samples are built afresh")
    }

    @Test("Its tokens set the space between samples and inside them, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ThemePickerTokens()
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        #expect(standard.samplePadding(in: theme) == theme.spacing.small)
        let custom = standard.overridden(by: ThemePickerTokens(samplePadding: theme.spacing.xSmall))
        #expect(custom.samplePadding(in: theme) == theme.spacing.xSmall)
        #expect(custom.spacing(in: theme) == theme.spacing.medium)
        #expect(Theme.Components().names(differingFrom: Theme.Components(themePicker: custom)) == ["themePicker"])
    }
}
