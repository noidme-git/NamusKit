import NamusKitCore
import SwiftUI

/// The form where a person sets what they're looking for, such as the age, the languages and the places they'd like
/// in a partner: each of the app's facets in turn, a Must match switch under each, and a bar with Save.
///
/// The form edits the selection and the facets that must match as the person chooses, through ``FacetSection``s and
/// their switches; Save hands them to the app's `save`, and the bar waits on it, with a spinner in its button. Save
/// turns on once the person changed something since the form showed, last saved, or the app last set what it holds,
/// such as once the person's saved preferences arrive, and off again once the app kept it. Where
/// `save` throws, the bar says "Couldn't do that. Try again.", VoiceOver announces it, and Save stays on to try again;
/// a `CancellationError` the app throws where it stopped the save itself isn't a failure, and says nothing.
/// The app's `save` runs to its end even where the form goes first, and the form tells how it went only while it's
/// there. The form brings no navigation of its own: push it, or put it in a sheet, under the app's own title.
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
/// VoiceOver reads each facet under its heading, as a ``FacetSection`` reads, then its Must match switch, named with
/// the facet's title, "Age, Must match", with a hint of what it does, and Voice Control answers to "Age must match";
/// then the bar: a failure, where there was one, and Save, "In progress" while the app saves. Its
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
    ///   - save: How the app keeps the choice and the musts; throw to say it couldn't, or `CancellationError` where
    ///     the app stopped it itself, which isn't a failure. The bar waits on it.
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
    /// What Save compares with: what the form held when it showed, last saved, or the app last set.
    @State private var baseline = PreferenceFormBaseline()
    /// The app's save under way, with what the form held as it started, or ended and not yet told; nil while none is.
    @State private var saving: Task<(ending: AwaitedWork.Ending, state: PreferenceFormState), Never>?
    /// Whether the last save failed.
    @State private var hasFailed = false

    /// The facets, their switches and the bar.
    public var body: some View {
        let metrics = PreferenceFormMetrics(theme.components.preferenceForm, in: theme)
        let events = PreferenceFormEvents(log: log)
        let current = PreferenceFormState(selection: selection, mustMatch: mustMatch)
        let hasChanges = PreferenceFormLook.hasChanges(current, since: baseline.saved)
        FacetList(
            facets: facets,
            selection: editedSelection,
            padding: metrics.padding,
            spacing: metrics.spacing
        ) { facet in
            Toggle(isOn: mustMatchBinding(facet.id, events: events)) {
                Text(PreferenceFormLook.mustMatchWords)
            }
            .viewAccessibility(PreferenceFormLook.mustMatchAccessibility(facet: facet.title))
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
        .onChange(of: current, initial: true) { _, state in
            baseline.hold(state)
        }
        .onOutcome(of: $saving) { saved in
            ended(saved.ending, saving: saved.state)
        }
    }

    /// Whether the app is saving.
    private var isSaving: Bool {
        saving != nil
    }

    /// The choice, as the facets edit it: each of their edits is the person's.
    private var editedSelection: Binding<FilterSelection> {
        Binding {
            selection
        } set: { chosen in
            guard chosen != selection else { return }
            baseline.personEdited(to: PreferenceFormState(selection: chosen, mustMatch: mustMatch))
            selection = chosen
        }
    }

    /// Whether the facet `facet` must match, as its switch reads and turns it: each turn is the person's.
    private func mustMatchBinding(_ facet: FilterFacet.ID, events: PreferenceFormEvents) -> Binding<Bool> {
        Binding {
            mustMatch.contains(facet)
        } set: { isOn in
            var musts = mustMatch
            PreferenceFormLook.setMustMatch(isOn, facet: facet, in: &musts, events: events)
            guard musts != mustMatch else { return }
            baseline.personEdited(to: PreferenceFormState(selection: selection, mustMatch: musts))
            mustMatch = musts
        }
    }

    /// Saves `state` through the app, to its end whatever becomes of the form (``AwaitedWork/start(_:)``): the bar
    /// waits on it.
    private func startSaving(_ state: PreferenceFormState, events: PreferenceFormEvents) {
        guard !isSaving else { return }
        hasFailed = false
        saving = AwaitedWork.start { [save] in
            (ending: await PreferenceFormLook.save(save, events: events), state: state)
        }
    }

    /// The save of `state` ended as `ending`, told while the form is there: once kept, Save compares with it; once
    /// failed, the bar says so, VoiceOver hears it, and Save stays on.
    private func ended(_ ending: AwaitedWork.Ending, saving state: PreferenceFormState) {
        switch ending {
        case .went:
            baseline.kept(state)
        case .failed:
            hasFailed = true
            FailureAnnouncement.announce(in: locale, through: announcer)
        case .cancelled:
            break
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
