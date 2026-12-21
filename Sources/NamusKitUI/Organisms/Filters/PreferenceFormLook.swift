import NamusKitCore
import SwiftUI

/// What a form of preferences holds, says and allows, and what its switches and its save do: pure value code, and the
/// seams its views go through.
enum PreferenceFormLook {
    /// How a save ended.
    enum SaveOutcome: Hashable, Sendable {
        /// The app kept the preferences.
        case saved
        /// The app couldn't keep them: the form says so, and keeps Save to try again.
        case failed
    }

    /// "Must match": the switch under a facet that makes it a must, so only what matches it is shown.
    static var mustMatchWords: LocalizedStringResource {
        LocalizedStringResource(
            "Must match",
            bundle: #bundle,
            comment: """
                A switch under one preference in a form of preferences, such as an age range or a language: on, the \
                preference is a must, and only what matches it is shown.
                """
        )
    }

    /// "Shows only what matches it": VoiceOver's hint on a Must match switch.
    static var mustMatchHint: LocalizedStringResource {
        LocalizedStringResource(
            "Shows only what matches it",
            bundle: #bundle,
            comment: """
                VoiceOver's hint on the Must match switch under one preference in a form of preferences: what turning \
                it on does.
                """
        )
    }

    /// "Age must match": another name Voice Control answers to for the Must match switch under the facet titled
    /// `facet`, so a person can say which of the switches they mean.
    static func mustMatchName(_ facet: Text) -> Text {
        Text(
            "\(facet) must match",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the Must match switch under one preference in a form of \
                preferences, starting with that preference's title, such as Age must match.
                """
        )
    }

    /// What VoiceOver hears of the Must match switch under the facet titled `facet`: the facet's title, then the
    /// switch's own name and state, "Age, Must match", with a hint of what it does; Voice Control answers to "Age must
    /// match", and to "Must match".
    static func mustMatchAccessibility(facet: Text) -> ViewAccessibility {
        ViewAccessibility(
            label: .wordsThenOwn(.given(facet)),
            hint: .kit(mustMatchHint),
            inputLabels: [.given(mustMatchName(facet)), .kit(mustMatchWords)]
        )
    }

    /// "Save", keyed as the form's: the button that keeps the changes made to the preferences. The English alone also
    /// names keeping a message's edit, ``KitWords/save``, which other languages may say otherwise.
    static var saveWords: LocalizedStringResource {
        LocalizedStringResource(
            "preference-form.save",
            defaultValue: "Save",
            bundle: #bundle,
            comment: """
                The button at the foot of a form of preferences, such as who a person wants to meet, that keeps the \
                changes made to them.
                """
        )
    }

    /// Whether `current` differs from what the form held when it showed or last saved, `saved`; nothing to save before
    /// the form has shown.
    static func hasChanges(_ current: PreferenceFormState, since saved: PreferenceFormState?) -> Bool {
        saved.map { $0 != current } ?? false
    }

    /// Whether Save can be tapped: once something changed, and not while a save runs.
    static func canSave(hasChanges: Bool, isSaving: Bool) -> Bool {
        hasChanges && !isSaving
    }

    /// What a Must match switch does: keeps the facet `facet` among those that must match, or not, and writes it with
    /// the facet redacted. Setting it as it already is changes and writes nothing.
    static func setMustMatch(
        _ isOn: Bool,
        facet: FilterFacet.ID,
        in mustMatch: inout Set<FilterFacet.ID>,
        events: PreferenceFormEvents
    ) {
        guard mustMatch.contains(facet) != isOn else { return }
        if isOn {
            mustMatch.insert(facet)
        } else {
            mustMatch.remove(facet)
        }
        events.mustMatchToggled(facet: facet, isOn: isOn)
    }

    /// What Save does: writes the tap, waits on the app's `save`, and writes how it ended; a failure is announced in
    /// `locale` through `announcer` too.
    @MainActor
    static func save(
        _ save: () async throws -> Void,
        events: PreferenceFormEvents,
        locale: Locale,
        announcer: Announcer
    ) async -> SaveOutcome {
        events.saveTapped()
        do {
            try await save()
            events.saved()
            return .saved
        } catch {
            events.saveFailed(error)
            FailureAnnouncement.announce(in: locale, through: announcer)
            return .failed
        }
    }
}

/// What Save compares a form of preferences with: what it held when it showed, last saved, or the app last set it to.
/// The person's edits through the form are told apart from the app's own changes, so only theirs turn Save on.
struct PreferenceFormBaseline: Equatable {
    /// What the form held when it showed, last saved, or the app last set; nil before it shows.
    private(set) var saved: PreferenceFormState?
    /// What the person's last edit through the form made it hold, until the form holds it.
    private var edit: PreferenceFormState?

    /// A person edited the form, through a facet or a switch, to hold `state`.
    mutating func personEdited(to state: PreferenceFormState) {
        edit = state
    }

    /// The form came to hold `state`, as it showed or since: the person's own edit leaves what Save compares with as it
    /// is; anything else, the form showing or the app setting what it holds, is what Save compares with from now on.
    mutating func hold(_ state: PreferenceFormState) {
        if state != edit {
            saved = state
        }
        edit = nil
    }

    /// The app kept `state`: Save compares with it.
    mutating func kept(_ state: PreferenceFormState) {
        saved = state
    }
}

/// What a form of preferences holds: the choice in its facets and the facets that must match. Save compares it with
/// what the form held when it showed, last saved, or the app last set.
struct PreferenceFormState: Hashable {
    /// The choice in the facets.
    let selection: FilterSelection
    /// The identifiers of the facets that must match.
    let mustMatch: Set<FilterFacet.ID>
}

/// What a form of preferences writes to the log, under "ui.preference-form": its showing, with how many facets it
/// offers; each Must match switch turned, with the facet redacted; and each save tapped, kept or failed. Never the
/// facets' titles or what's chosen.
struct PreferenceFormEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.preference-form"

    /// Events written to `log`, under the form's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The form appeared, offering `facetCount` facets.
    func appeared(_ facetCount: Int) {
        log.notice("appeared facets=\(facetCount)")
    }

    /// The facets offered changed to `facetCount` while it showed.
    func changed(_ facetCount: Int) {
        log.notice("changed facets=\(facetCount)")
    }

    /// The form went.
    func disappeared() {
        log.notice("disappeared")
    }

    /// A person turned the facet `facet`'s Must match switch on or off.
    func mustMatchToggled(facet: FilterFacet.ID, isOn: Bool) {
        log.debug("mustMatchToggled facet=\(redacted: facet) on=\(isOn)")
    }

    /// A person tapped Save.
    func saveTapped() {
        log.info("saveTapped")
    }

    /// The app kept the preferences.
    func saved() {
        log.info("saved")
    }

    /// The app couldn't keep them, with `error`.
    func saveFailed(_ error: any Error) {
        log.error("saveFailed error=\(error)")
    }
}

/// A form of preferences' padding and spacing where it's drawn: its tokens over the theme's, at the density there.
struct PreferenceFormMetrics: Hashable {
    /// The space around its facets.
    let padding: CGFloat
    /// The space between one facet and the next.
    let spacing: CGFloat

    /// The metrics of a form with `tokens` in `theme`.
    init(_ tokens: PreferenceFormTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.large)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)
    }
}
