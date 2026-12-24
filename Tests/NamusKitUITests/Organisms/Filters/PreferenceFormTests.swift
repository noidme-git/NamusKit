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

    @Test("Saving writes the tap and the outcome; a failure is written at error, never the choice; a cancel, nothing")
    func saving() async {
        let log = ComponentLog()
        let events = PreferenceFormEvents(log: log.log)
        var saving = Saving()
        let saved = await Look.save({ try saving.run() }, events: events)
        #expect(saved == .went)
        saving.failure = Offline.noConnection
        let failed = await Look.save({ try saving.run() }, events: events)
        #expect(failed == .failed)
        #expect(saving.runs == 2)
        let cancelled = await Look.save({ throw CancellationError() }, events: events)
        #expect(cancelled == .cancelled, "the app stopped its own save: no failure")
        #expect(log.written == [
            Written(.info, "saveTapped"),
            Written(.info, "saved"),
            Written(.info, "saveTapped"),
            Written(.error, "saveFailed error=Offline.noConnection"),
            Written(.info, "saveTapped")
        ], "a cancelled save writes its tap, and nothing of how it ended")
    }

    /// A save's failure was announced by the save's own task, whether or not the form was still there.
    @Test("Drawn, a save that fails is told while the form is there: the bar says so, and VoiceOver hears it")
    func failureTold() async throws {
        let heard = HeardAnnouncements()
        let answer = LoadGate()
        let drawn = DrawnAccessibility(
            SavedPreferences {
                await answer.load()
                throw Offline.noConnection
            }
            .environment(\.announcer, Announcer { heard.announce($0) })
            .frame(width: 360, height: 640)
        )
        let isSave: (ViewAccessibility) -> Bool = { $0.activation?.value(as: ActionBarLook.Action.self) == .tap }
        // The person moves the age range, then saves; the save fails once the bar waits on it.
        try drawn.adjust(.increment)
        await Self.settle(drawn)
        try drawn.activate(where: isSave)
        await Self.settle(drawn)
        #expect(heard.words.last == "In progress", "the bar waits")
        answer.open()
        await Self.settle(drawn)
        #expect(heard.words.last == "Couldn't do that. Try again.")
        #expect(heard.words.filter { $0 == "Couldn't do that. Try again." }.count == 1, "once")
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

    /// Every Must match switch read and answered to the same words, so VoiceOver and Voice Control couldn't tell which
    /// facet's switch was which.
    @Test("Drawn, each facet has its own Must match switch, named with the facet's title, and the bar holds Save")
    func drawn() {
        let form = PreferenceForm(
            Self.facets,
            selection: .constant(FilterSelection()),
            mustMatch: .constant(["age"])
        ) {}
        let applied = AppliedAccessibilityReading.values(in: form.frame(width: 360, height: 640))
        #expect(applied.contains(ActionBarLook.accessibility), "the bar, with Save")
        #expect(applied.contains(Look.mustMatchAccessibility(facet: Self.age.title)))
        #expect(applied.contains(Look.mustMatchAccessibility(facet: Self.verified.title)))
        let age = AccessibilityWords(Look.mustMatchAccessibility(facet: Self.age.title))
        #expect(age.label == "Age", "then the switch's own words, Must match")
        #expect(age.hint == "Shows only what matches it")
        #expect(age.inputLabels == ["Age must match", "Must match"])
    }

    @Test("Save compares with what the app last set: only the person's own edits turn it on, and a save turns it off")
    func baseline() {
        var baseline = PreferenceFormBaseline()
        let shown = PreferenceFormState(selection: FilterSelection(), mustMatch: [])
        baseline.hold(shown)
        #expect(baseline.saved == shown, "as it shows")
        // The person's kept preferences arrive after the form shows: the app's, nothing to save.
        let kept = PreferenceFormState(selection: FilterSelection(), mustMatch: ["age"])
        baseline.hold(kept)
        #expect(baseline.saved == kept)
        #expect(!Look.hasChanges(kept, since: baseline.saved))
        // The person turns Age's switch off: theirs.
        baseline.personEdited(to: shown)
        baseline.hold(shown)
        #expect(baseline.saved == kept)
        #expect(Look.hasChanges(shown, since: baseline.saved))
        // The app keeps it.
        baseline.kept(shown)
        #expect(!Look.hasChanges(shown, since: baseline.saved))
        // An edit the app replaced before it showed: the app's wins, and Save compares with it.
        baseline.personEdited(to: kept)
        var chosen = FilterSelection()
        chosen.set(.toggledOn, for: Self.verified)
        let replaced = PreferenceFormState(selection: chosen, mustMatch: [])
        baseline.hold(replaced)
        #expect(baseline.saved == replaced)
    }

    /// Save compared with what the form held as it first showed, so preferences the app loaded after that turned Save
    /// on with nothing changed.
    @Test("Drawn, Save stays off as the app sets what the form holds, and turns on at the person's own change")
    func appChanges() async throws {
        let page = PreferencesPage()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(PreferencesPageView(page: page).frame(width: 360, height: 640).log(log.log))
        let isSave: (ViewAccessibility) -> Bool = { $0.activation?.value(as: ActionBarLook.Action.self) == .tap }
        #expect(throws: DrawnAccessibility.Missing.self, "nothing changed yet") { try drawn.activate(where: isSave) }
        page.mustMatch = ["age"]
        await Self.settle(drawn)
        #expect(throws: DrawnAccessibility.Missing.self, "the app's change is nothing to save") {
            try drawn.activate(where: isSave)
        }
        // The person moves the age range.
        try drawn.adjust(.increment)
        await Self.settle(drawn)
        try drawn.activate(where: isSave)
        #expect(log.written.contains(Written(.info, "primaryTapped")))
    }

    /// Draws `drawn` again after letting the main actor run what the last change scheduled, as a screen's next updates
    /// would.
    private static func settle(_ drawn: DrawnAccessibility) async {
        for _ in 0..<5 {
            await Task.yield()
            drawn.redraw()
        }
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

/// A screen's preferences as an app's model holds them, which the app sets as they arrive.
@MainActor
@Observable
private final class PreferencesPage {
    /// The choice in the facets.
    var selection = FilterSelection()
    /// The facets that must match.
    var mustMatch: Set<FilterFacet.ID> = []
}

/// The screen drawn: the form over the model's preferences, as an app's is.
private struct PreferencesPageView: View {
    @Bindable var page: PreferencesPage

    var body: some View {
        PreferenceForm(PreferenceFormTests.facets, selection: $page.selection, mustMatch: $page.mustMatch) {}
    }
}

/// A form of preferences over the test's facets, holding its own choice, which `save` keeps.
private struct SavedPreferences: View {
    let save: @MainActor () async throws -> Void
    @State private var selection = FilterSelection()
    @State private var mustMatch: Set<FilterFacet.ID> = []

    var body: some View {
        PreferenceForm(PreferenceFormTests.facets, selection: $selection, mustMatch: $mustMatch, save: save)
    }
}
