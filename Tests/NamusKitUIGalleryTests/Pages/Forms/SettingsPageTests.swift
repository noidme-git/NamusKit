import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The app's settings: its sections and rows in order, a search that finds settings by their names and the words
/// they're about, the choices each value offers and where they start, the notes under the sections, a failed load,
/// what each state writes (never what was searched for), and its drawing in both directions and at the largest text
/// size.
@MainActor
struct SettingsPageTests {
    private static let locale = Locale(identifier: "en_IN")

    /// What a log must never hold: the words searched for, and who the person is.
    private static let hidden: [String] = {
        let profile = ProfileDraft(.editing).fields
        return ["photo", "zebra", profile.name, profile.work]
    }()

    @Test("Every setting shows in its section, in order, with the notes under the sections")
    func sections() {
        let settings = SettingsChoices(.settings)
        let groups = settings.sections(locale: Self.locale)
        #expect(groups.map(\.section) == [.privacy, .notifications, .appearance, .data, .about])
        #expect(groups.flatMap(\.rows) == [
            .lastSeen, .profilePhoto, .readReceipts,
            .messageAlerts, .groupAlerts, .previews,
            .theme,
            .mediaDownload, .lessDataForCalls,
            .version
        ])
        #expect(settings.showsFootnotes)
        #expect(!settings.isSearching)
    }

    @Test("A search finds settings by their names and what they're about, in any case, without the notes")
    func search() {
        var settings = SettingsChoices(.settings)
        settings.query = "photo"
        #expect(settings.isSearching)
        #expect(settings.sections(locale: Self.locale) == [
            SettingsGroup(section: .privacy, rows: [.profilePhoto]),
            SettingsGroup(section: .data, rows: [.mediaDownload])
        ])
        #expect(!settings.showsFootnotes)
        settings.query = "DARK"
        #expect(settings.sections(locale: Self.locale) == [SettingsGroup(section: .appearance, rows: [.theme])])
        settings.query = "read receipts"
        #expect(settings.sections(locale: Self.locale) == [SettingsGroup(section: .privacy, rows: [.readReceipts])])
        settings.query = "ticks"
        #expect(settings.sections(locale: Self.locale) == [SettingsGroup(section: .privacy, rows: [.readReceipts])])
        settings.query = "blue"
        #expect(settings.sections(locale: Self.locale).isEmpty, "no other app's words for its ticks")
        settings.query = "   "
        #expect(!settings.isSearching)
        #expect(settings.sections(locale: Self.locale).count == 5)
        #expect(settings.showsFootnotes)
    }

    @Test("The search states: one finds a setting in two sections, the other finds none")
    func searchStates() {
        let searching = SettingsChoices(.searching)
        #expect(searching.sections(locale: Self.locale).flatMap(\.rows) == [.profilePhoto, .mediaDownload])
        let none = SettingsChoices(.noResults)
        #expect(none.isSearching)
        #expect(none.sections(locale: Self.locale).isEmpty)
    }

    @Test("Each choice offers its options in order; media waits for Wi-Fi, and only contacts see when you were last on")
    func choices() {
        #expect(SettingsAudience.allCases.map(\.title) == ["Everyone", "My contacts", "Nobody"])
        #expect(SettingsDownload.allCases.map(\.title) == ["Wi-Fi and mobile data", "Wi-Fi only", "Never"])
        let settings = SettingsChoices(.settings)
        #expect(settings.mediaDownload == .wifiOnly)
        #expect(settings.lastSeen == .contacts)
        #expect(settings.profilePhoto == .everyone)
        #expect(!settings.usesLessDataForCalls)
        #expect(settings.family == .glass)
        #expect(settings.appearance == .system)
    }

    @Test("Privacy's note says what read receipts do, with more a tap away; the shorter notes have nothing more")
    func footnotes() throws {
        let privacy = try #require(SettingsSection.privacy.footnote)
        #expect(privacy.text.contains("read receipts"))
        #expect(privacy.learnMore != nil)
        #expect(SettingsSection.data.footnote?.learnMore == nil)
        #expect(SettingsSection.notifications.footnote?.learnMore == nil)
        #expect(SettingsSection.about.footnote == nil)
    }

    @Test("Each state is shown in its phase; a failed load loads again", arguments: [
        (SettingsState.settings, ContentPhase.loaded),
        (.searching, .loaded),
        (.noResults, .loaded),
        (.failed, .failed),
        (.loading, .loading)
    ])
    func phases(state: SettingsState, phase: ContentPhase) {
        var settings = SettingsChoices(state)
        #expect(settings.phase == phase)
        settings.reload()
        if state == .failed {
            #expect(settings.phase == .loaded)
        }
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the search or the person",
          arguments: [
              (SettingsState.settings, "appeared phase=loaded"),
              (.searching, "appeared phase=loaded"),
              // A search that finds nothing writes the app's phase, not the empty content it shows.
              (.noResults, "appeared phase=loaded"),
              (.failed, "appeared phase=failed"),
              (.loading, "appeared phase=loading")
          ])
    func states(state: SettingsState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { SettingsPage(state: state) })
        let written = PageChecks.written(entries, in: SettingsTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("A search writes how many settings it found, never what was typed", arguments: [
        (SettingsState.searching, 2),
        (.noResults, 0)
    ])
    func searchWritten(state: SettingsState, found: Int) {
        let entries = PageChecks.entries(of: NavigationStack { SettingsPage(state: state) })
        let written = PageChecks.written(entries, in: SettingsTemplateEvents.category)
        #expect(written.contains(Written(.debug, "searched resultCount=\(found)")))
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left",
          arguments: SettingsState.allCases)
    func draws(state: SettingsState) throws {
        try PhoneScreen.expectDraws(SettingsPage(state: state))
    }

    @Test("At the largest text size the settings still draw inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(SettingsPage(state: .settings).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: SettingsPage(state: .settings).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
