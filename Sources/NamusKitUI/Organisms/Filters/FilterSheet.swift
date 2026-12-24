import NamusKitCore
import SwiftUI

/// The sheet where people set every filter on a list at once: each of the app's facets in turn, under the title
/// "Filters", and a bar with "Clear All" and a button that shows how many results the choice finds, such as "Show 128
/// Results", which applies it and closes the sheet.
///
/// The sheet edits the selection it's given as people choose, facet by facet, through ``FacetSection``s, one under
/// another, or in two panes where the app sets ``FilterSheetStyle/panes`` and there are two facets or more: the facets'
/// names in a ``RailSplit``'s rail, each with how many of its choices are made, beside the options of the one chosen
/// there, the first as it opens. At accessibility text sizes the panes give way to the facets one under another. The
/// sheet edits the selection so the app can count the results as the choice changes and pass the count back; while
/// it counts, pass
/// nil, and the button says "Show Results". A choice that finds nothing can't be applied: the button says "Show 0
/// Results" and waits for another choice. Give it a copy of the list's selection, taken as the sheet opens, and copy
/// it back in `onApply`, so that closing the sheet with Close leaves the list as it was. It brings its own navigation
/// stack, so a long list of options opens inside it.
///
/// ```swift
/// Button("Filters") {
///     draft = filters
///     showsFilters = true
/// }
/// .sheet(isPresented: $showsFilters) {
///     FilterSheet(facets, selection: $draft, resultCount: results.count(for: draft)) {
///         filters = draft
///     }
/// }
/// ```
///
/// - States: nothing chosen, some chosen; counting, a count, none found; stacked, or in two panes with a facet open.
/// - Interactions: choosing in each facet; opening a facet in the rail; Clear All, which clears the sheet's own
///   facets and leaves any other of the list's as they are, while one of them has a choice; the main button, which
///   applies and closes; Close.
///
/// VoiceOver reads the title, then each facet under its heading, then the bar: Clear All and the main button, whose
/// title says the count; a choice that finds nothing leaves the main button dimmed. In two panes it reads the rail
/// first, each facet by its name and how many are chosen in it, "Brand, 2 chosen", with its place, then the open
/// facet's options. Its facets scroll under the bar,
/// which stays at the bottom, and every part mirrors in right-to-left languages and grows with Dynamic Type. Its
/// padding and the space between its facets come from ``FilterSheetTokens``, and its sheet is the theme's
/// ``SurfaceRole/sheet`` surface.
///
/// It writes to the log under "ui.filter-sheet": at notice as it appears and goes, with how many facets it offers; at
/// info the choice applied, with how many facets have a choice, Clear All, and in two panes each facet a person opens,
/// by its place; at debug the count of results it opens with and each new one; at warning a choice that finds none,
/// the one it opens with too. Never the facets' titles or what's chosen. Its facets write their own under
/// "ui.facet-section", its rail under "ui.rail-split", and its bar under "ui.action-bar".
///
/// For one quick filter beside a list, name its facet in ``FilterBar``'s `quickFacets`: its chip opens this sheet with
/// that one facet, whose Clear All clears only it. For a filter that applies as soon as it's chosen, with no Show
/// button, put a ``FacetSection`` on the screen.
///
/// - Made of: a `NavigationStack` and a `ScrollView` of ``FacetSection``s, the one ``PreferenceForm`` shows too, or a
///   ``RailSplit`` of the facets' names, each with a ``Badge`` of its count, beside one ``FacetSection``; with Close,
///   and an ``ActionBar``.
/// - Used by: an app's search and list screens, in a sheet.
public struct FilterSheet: View {
    private let facets: [FilterFacet]
    @Binding private var selection: FilterSelection
    private let resultCount: Int?
    private let onApply: () -> Void

    /// Creates a filter sheet.
    ///
    /// - Parameters:
    ///   - facets: The facets to choose in, in the order they show.
    ///   - selection: The choice the sheet edits, a copy of the list's, so Close leaves the list as it was.
    ///   - resultCount: How many results the choice finds, as the app counts them; nil while it counts.
    ///   - onApply: What the main button does before the sheet closes, such as copying the choice to the list.
    public init(
        _ facets: [FilterFacet],
        selection: Binding<FilterSelection>,
        resultCount: Int?,
        onApply: @escaping () -> Void
    ) {
        self.facets = facets
        _selection = selection
        self.resultCount = resultCount
        self.onApply = onApply
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.filterSheetStyle) private var style
    @EnvironmentLog private var log
    /// The facet a person opened in the rail, in two panes; nil, as the sheet opens, for the first.
    @State private var openFacetID: FilterFacet.ID?

    /// The sheet's content.
    public var body: some View {
        let metrics = FilterSheetMetrics(theme.components.filterSheet, in: theme)
        let events = FilterSheetEvents(log: log)
        NavigationStack {
            facetsView(metrics: metrics, events: events)
                .navigationTitle(Text(KitWords.filters))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text(KitWords.close)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    ActionBar(
                        primary: BarAction(
                            FilterSheetLook.showTitle(resultCount: resultCount),
                            isEnabled: FilterSheetLook.canApply(resultCount: resultCount)
                        ) {
                            FilterSheetLook.apply(selection, events: events, onApply: onApply)
                            dismiss()
                        },
                        secondary: BarAction(
                            KitWords.clearAll,
                            isEnabled: FilterSheetLook.canClear(selection, facets: facets)
                        ) {
                            FilterSheetLook.clearAll(&selection, facets: facets, events: events)
                        }
                    )
                }
        }
        .sheetSurface()
        .logsShowing(facets.count, as: FilterSheetEvents.self)
        .onChange(of: resultCount, initial: true) { _, count in
            FilterSheetLook.countChanged(to: count, events: events)
        }
    }

    /// The facets: in two panes where the app asks for them, the text leaves room and there are two or more, else one
    /// under another.
    @ViewBuilder
    private func facetsView(metrics: FilterSheetMetrics, events: FilterSheetEvents) -> some View {
        if FilterSheetLook.showsPanes(style, facetCount: facets.count, stacksContent: theme.stacksContent),
            let open = FilterSheetLook.openFacet(openFacetID, in: facets) {
            FilterSheetPanes(
                facets: facets,
                selection: $selection,
                open: Binding {
                    open.id
                } set: { id in
                    openFacetID = FilterSheetLook.open(id, in: facets, events: events) ?? openFacetID
                },
                padding: metrics.padding
            )
        } else {
            FacetList(facets: facets, selection: $selection, padding: metrics.padding, spacing: metrics.spacing)
        }
    }
}

#Preview("Filter sheet") {
    @Previewable @State var selection = FilterSelection()
    ThemesPreview {
        FilterSheet(
            [
                FilterFacet(id: "verified", title: Text(verbatim: "Verified only"), kind: .toggle),
                FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating())
            ],
            selection: $selection,
            resultCount: 128
        ) {}
        .frame(width: 360, height: 560)
    }
}
