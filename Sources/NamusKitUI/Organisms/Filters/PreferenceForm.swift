import NamusKitCore
import SwiftUI

/// The form where a person sets what they're looking for, such as the age, the languages and the places they'd like
/// in a partner: each of the app's facets in turn, a Must match switch under each, and a bar with Save.
///
/// The form edits the selection and the facets that must match as the person chooses, through ``FacetSection``s and
/// their switches; Save hands them to the app's `save`, and the bar waits on it, with a spinner in its button. Save
/// turns on once something changed since the form showed or last saved, and off again once the app kept it. Where
/// `save` throws, the bar says "Couldn't do that. Try again.", VoiceOver announces it, and Save stays on to try again.
/// The form brings no navigation of its own: push it, or put it in a sheet, under the app's own title.
///
/// ```swift
/// PreferenceForm(facets, selection: $preferences, mustMatch: $musts) {
///     try await profile.savePreferences(preferences, musts: musts)
/// }
/// .navigationTitle("Partner preferences")
/// ```
///
/// - States: as it showed, changed, saving, saved, failed; each facet a must or not.
/// - Interactions: choosing in each facet; turning a facet's Must match on and off; Save.
///
/// VoiceOver reads each facet under its heading, as a ``FacetSection`` reads, then its Must match switch, with a hint
/// of what it does; then the bar: a failure, where there was one, and Save, "In progress" while the app saves. Its
/// facets scroll under the bar, which stays at the bottom, and every part mirrors in right-to-left languages and grows
/// with Dynamic Type. Its padding and the space between its facets come from ``PreferenceFormTokens``.
///
/// It writes to the log under "ui.preference-form": at notice as it appears and goes, with how many facets it offers;
/// at debug each Must match switch turned, with the facet redacted; at info each Save tapped and each save kept; at
/// error a save that failed, with the error's summary. Never the facets' titles or what's chosen. Its facets write
/// their own under "ui.facet-section", and its bar under "ui.action-bar".
///
/// Don't use it to filter a list of results for a while: that's a ``FilterSheet``, whose choice the list applies, not
/// saves.
///
/// - Made of: the `ScrollView` of ``FacetSection``s a ``FilterSheet`` shows, a `Toggle` under each, and an
///   ``ActionBar`` whose summary is a failure in a text role.
/// - Used by: an app's partner, search and alert preferences.
public struct PreferenceForm: View {
    private let facets: [FilterFacet]
    @Binding private var selection: FilterSelection
    @Binding private var mustMatch: Set<FilterFacet.ID>
    private let save: @MainActor () async throws -> Void

    /// Creates a form of preferences.
    ///
    /// - Parameters:
    ///   - facets: The facets to choose in, in the order they show.
    ///   - selection: The choice the form edits.
    ///   - mustMatch: The identifiers of the facets that must match, which their switches edit.
    ///   - save: How the app keeps the choice and the musts; throw to say it couldn't. The bar waits on it.
    public init(
        _ facets: [FilterFacet],
        selection: Binding<FilterSelection>,
        mustMatch: Binding<Set<FilterFacet.ID>>,
        save: @escaping @MainActor () async throws -> Void
    ) {
        self.facets = facets
        _selection = selection
        _mustMatch = mustMatch
        self.save = save
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// What the form held when it showed or last saved: what Save compares with.
    @State private var savedState: PreferenceFormState?
    /// Whether the app is saving.
    @State private var isSaving = false
    /// Whether the last save failed.
    @State private var hasFailed = false

    /// The facets, their switches and the bar.
    public var body: some View {
        let metrics = PreferenceFormMetrics(theme.components.preferenceForm, in: theme)
        let events = PreferenceFormEvents(log: log)
        let current = PreferenceFormState(selection: selection, mustMatch: mustMatch)
        let hasChanges = PreferenceFormLook.hasChanges(current, since: savedState)
        FacetList(facets: facets, selection: $selection, padding: metrics.padding, spacing: metrics.spacing) { facet in
            Toggle(isOn: mustMatchBinding(facet.id, events: events)) {
                Text(PreferenceFormLook.mustMatchWords)
            }
            .viewAccessibility(PreferenceFormLook.mustMatchAccessibility)
        }
        .safeAreaInset(edge: .bottom) {
            ActionBar(
                isLoading: isSaving,
                primary: BarAction(
                    PreferenceFormLook.saveWords,
                    isEnabled: PreferenceFormLook.canSave(hasChanges: hasChanges, isSaving: isSaving)
                ) {
                    startSaving(current, events: events)
                }
            ) {
                if hasFailed {
                    Text(KitWords.couldNotDoThat)
                        .textRole(.danger)
                }
            }
        }
        .logsShowing(facets.count, as: PreferenceFormEvents.self)
        .onAppear {
            if savedState == nil {
                savedState = current
            }
        }
    }

    /// Whether the facet `facet` must match, as its switch reads and turns it.
    private func mustMatchBinding(_ facet: FilterFacet.ID, events: PreferenceFormEvents) -> Binding<Bool> {
        Binding {
            mustMatch.contains(facet)
        } set: { isOn in
            PreferenceFormLook.setMustMatch(isOn, facet: facet, in: &mustMatch, events: events)
        }
    }

    /// Saves `state` through the app: the bar waits on it; once kept, Save compares with it; once failed, the bar says
    /// so and Save stays on.
    private func startSaving(_ state: PreferenceFormState, events: PreferenceFormEvents) {
        guard !isSaving else { return }
        isSaving = true
        hasFailed = false
        Task { @MainActor in
            let outcome = await PreferenceFormLook.save(save, events: events, locale: locale, announcer: announcer)
            isSaving = false
            switch outcome {
            case .saved: savedState = state
            case .failed: hasFailed = true
            }
        }
    }
}

#Preview("Preference form") {
    @Previewable @State var selection = FilterSelection()
    @Previewable @State var mustMatch: Set<FilterFacet.ID> = ["age"]
    ThemesPreview {
        PreferenceForm(
            [
                FilterFacet(id: "age", title: Text(verbatim: "Age"), kind: .range(18...60, step: 1, format: .number)),
                FilterFacet(id: "verified", title: Text(verbatim: "Verified profiles only"), kind: .toggle)
            ],
            selection: $selection,
            mustMatch: $mustMatch
        ) {}
        .frame(width: 360, height: 560)
    }
}
