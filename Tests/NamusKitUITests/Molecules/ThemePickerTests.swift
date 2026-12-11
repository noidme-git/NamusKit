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
        #expect(!ThemePickerLook.choiceAccessibility(.glass, isSelected: false).traits.contains(.isSelected))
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
        #expect(!applied.contains(ThemePickerLook.choiceAccessibility(.outlined, isSelected: false)))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 3)
    }

    @Test("Choosing a family or an appearance is written at info by its name, then set")
    func choosing() {
        let log = MoleculeLog()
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
        let log = MoleculeLog()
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
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let picker = ThemePicker(selection: .constant(family), appearance: .constant(.system))
        try MoleculeDirection.expectDraws(picker, width: 340, height: 360, family: family, direction: direction)
    }

    @Test(
        "It draws inside its frame on a narrow phone, at the largest text size too",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        let picker = ThemePicker(selection: .constant(.highContrast), appearance: .constant(.system))
        try MoleculeScripts.expectInside(picker, textSize: textSize, width: MoleculeScripts.narrowWidth)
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
