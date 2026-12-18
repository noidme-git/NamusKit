import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PreferenceFormTests {
    static let age = FilterFacet(
        id: "age",
        title: Text(verbatim: "Age"),
        kind: .range(18...60, step: 1, format: .number)
    )
    static let verified = FilterFacet(id: "verified", title: Text(verbatim: "Verified profiles only"), kind: .toggle)
    static let facets = [age, verified]
    private typealias Look = PreferenceFormLook
    private typealias Written = LogCoverageTests.Written

    /// A save the test settles: it succeeds, or throws `failure`.
    private struct Saving {
        var failure: (any Error)?
        var runs = 0

        mutating func run() throws {
            runs += 1
            if let failure { throw failure }
        }
    }

    private enum Offline: Error {
        case noConnection
    }

    @Test("A facet that must match is kept by its identifier, and the log writes it redacted, never its title")
    func mustMatch() {
        let log = ComponentLog()
        let events = PreferenceFormEvents(log: log.log)
        var must: Set<String> = []
        Look.setMustMatch(true, facet: "age", in: &must, events: events)
        #expect(must == ["age"])
        Look.setMustMatch(true, facet: "age", in: &must, events: events)
        #expect(must == ["age"], "already on: no change, nothing written")
        Look.setMustMatch(false, facet: "age", in: &must, events: events)
        #expect(must.isEmpty)
        #expect(log.written == [
            Written(.debug, "mustMatchToggled facet=<redacted> on=true"),
            Written(.debug, "mustMatchToggled facet=<redacted> on=false")
        ])
    }

    @Test("Save is on once something changed since the form showed or last saved, and off while it saves")
    func changes() {
        var chosen = FilterSelection()
        let before = PreferenceFormState(selection: chosen, mustMatch: [])
        #expect(!Look.hasChanges(before, since: before))
        #expect(!Look.hasChanges(before, since: nil), "not yet seen: nothing to save")
        chosen.set(.toggledOn, for: Self.verified)
        #expect(Look.hasChanges(PreferenceFormState(selection: chosen, mustMatch: []), since: before))
        #expect(Look.hasChanges(PreferenceFormState(selection: FilterSelection(), mustMatch: ["age"]), since: before))
        #expect(Look.canSave(hasChanges: true, isSaving: false))
        #expect(!Look.canSave(hasChanges: true, isSaving: true))
        #expect(!Look.canSave(hasChanges: false, isSaving: false))
    }

    @Test("Saving writes the tap and the outcome; a failure is written at error and announced, never the choice")
    func saving() async {
        let log = ComponentLog()
        let events = PreferenceFormEvents(log: log.log)
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let english = Locale(identifier: "en_IN")
        var saving = Saving()
        let saved = await Look.save({ try saving.run() }, events: events, locale: english, announcer: announcer)
        #expect(saved == .saved)
        #expect(heard.words.isEmpty, "a save that worked is told by Save turning off")
        saving.failure = Offline.noConnection
        let failed = await Look.save({ try saving.run() }, events: events, locale: english, announcer: announcer)
        #expect(failed == .failed)
        #expect(heard.words == ["Couldn't do that. Try again."])
        #expect(saving.runs == 2)
        #expect(log.written == [
            Written(.info, "saveTapped"),
            Written(.info, "saved"),
            Written(.info, "saveTapped"),
            Written(.error, "saveFailed error=Offline.noConnection")
        ])
    }

    @Test("Its showing is written at notice, with how many facets it offers")
    func showing() {
        let log = ComponentLog()
        let events = PreferenceFormEvents(log: log.log)
        events.appeared(2)
        events.changed(3)
        events.disappeared()
        #expect(log.written == [
            Written(.notice, "appeared facets=2"),
            Written(.notice, "changed facets=3"),
            Written(.notice, "disappeared")
        ])
    }

    @Test("Drawn, each facet has its own Must match switch, and the bar holds Save")
    func drawn() {
        let form = PreferenceForm(
            Self.facets,
            selection: .constant(FilterSelection()),
            mustMatch: .constant(["age"])
        ) {}
        let applied = AppliedAccessibilityReading.values(in: form.frame(width: 360, height: 640))
        #expect(applied.contains(ActionBarLook.accessibility), "the bar, with Save")
        #expect(applied.filter { $0 == Look.mustMatchAccessibility }.count == 2, "one switch for each facet")
        #expect(AccessibilityWords(Look.mustMatchAccessibility).hint == "Shows only what matches it")
    }

    @Test(
        "It draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow under its bar.
        try ComponentDirection.expectDraws(
            PreferenceForm(Self.facets, selection: .constant(FilterSelection()), mustMatch: .constant([])) {}
                .padding(20),
            width: 400,
            height: 680,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen")
    func largest() throws {
        try ComponentScripts.expectInside(
            PreferenceForm(Self.facets, selection: .constant(FilterSelection()), mustMatch: .constant(["age"])) {}
                .padding(20)
                .frame(height: 900),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding and the space between its facets come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PreferenceFormMetrics(PreferenceFormTokens(), in: theme)
        #expect(standard.padding == theme.spacing.large)
        #expect(standard.spacing == theme.spacing.large)
        let custom = PreferenceFormMetrics(PreferenceFormTokens(padding: 20, spacing: 10), in: theme)
        #expect(custom.padding == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(
            PreferenceFormTokens().overridden(by: PreferenceFormTokens(spacing: 4)) == PreferenceFormTokens(spacing: 4)
        )
    }

    /// Its button said the kit's "Save", which main gave to keeping a message's edit, so no language could say the
    /// two apart.
    @Test("Its Save is the form's own word, keyed apart from the message editor's")
    func saveIsTheForms() {
        #expect(PreferenceFormLook.saveWords.key == "preference-form.save")
        #expect(String(localized: PreferenceFormLook.saveWords) == "Save")
        #expect(PreferenceFormLook.saveWords.key != KitWords.save.key)
    }
}
