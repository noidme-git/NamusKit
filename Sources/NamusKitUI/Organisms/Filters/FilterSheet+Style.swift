import SwiftUI

/// How the filter sheets in a part of an app lay out their facets: one under another, or in two panes, the facets'
/// names in a rail beside the chosen facet's options.
///
/// Set it with `filterSheetStyle(_:)`:
///
/// ```swift
/// FilterSheet(facets, selection: $draft, resultCount: results.count(for: draft)) { filters = draft }
///     .filterSheetStyle(.panes)
/// ```
public struct FilterSheetStyle: Sendable, Hashable {
    /// Whether the facets show in two panes.
    let isPanes: Bool

    /// Each facet in turn, under its heading, in one column that scrolls. The default.
    public static let stacked = FilterSheetStyle(isPanes: false)

    /// The facets' names in a rail at the leading edge, each with how many of its choices are made, beside the options
    /// of the facet chosen in it, which scroll on their own; for a sheet of many facets, such as a shop's brands,
    /// sizes, colours and prices. At accessibility text sizes, where a rail and its pane leave too little room for
    /// large words, the facets stack, as ``stacked`` does.
    public static let panes = FilterSheetStyle(isPanes: true)
}

extension View {
    /// Sets how the filter sheets in this view lay out their facets: stacked, the default, or in two panes.
    ///
    /// ```swift
    /// FilterSheet(facets, selection: $draft, resultCount: count) { apply() }
    ///     .filterSheetStyle(.panes)
    /// ```
    ///
    /// In two panes, VoiceOver reads the rail first, each facet as a button by its name and how many are chosen in
    /// it, "Brand, 2 chosen", with its place, "1 of 4", selected while its options show; then the options. The rail
    /// sits at the leading edge, so on the right in right-to-left languages. The sheet writes each facet a person opens
    /// in the rail, by its place, as "facetOpened" under "ui.filter-sheet"; its rail writes the choice under
    /// "ui.rail-split".
    ///
    /// - Made of: the setting the filter sheets under it read.
    /// - Used by: an app's search and list screens with many facets to filter by.
    public func filterSheetStyle(_ style: FilterSheetStyle) -> some View {
        environment(\.filterSheetStyle, style)
    }
}

extension EnvironmentValues {
    /// How the filter sheets here lay out their facets: ``FilterSheetStyle/stacked`` unless a view above set another
    /// with `filterSheetStyle(_:)`.
    @Entry var filterSheetStyle = FilterSheetStyle.stacked
}

/// A filter sheet's facets in two panes: their names in a rail, each with how many of its choices are made, beside the
/// open facet's options, the sheet's padding round them.
///
/// Internal: ``FilterSheet`` shows it in the panes style, at the text sizes that leave room for it.
struct FilterSheetPanes: View {
    /// The facets, in the order the rail shows them.
    let facets: [FilterFacet]
    /// The choice the facets edit.
    @Binding var selection: FilterSelection
    /// The identifier of the facet whose options show, which a choice in the rail changes.
    let open: Binding<FilterFacet.ID>
    /// The space round the open facet's options.
    let padding: CGFloat

    var body: some View {
        RailSplit(items: facets, selection: open) { facet in
            FilterSheetRailEntry(
                title: facet.title,
                chosenCount: FilterSheetLook.chosenCount(in: selection, facet: facet)
            )
        } pane: { facet in
            FacetSection(facet, selection: $selection)
                .padding(.vertical, padding)
        }
        .padding(.horizontal, padding)
    }
}

/// A facet's entry in a filter sheet's rail: its name, with a ``Badge`` under it counting what's chosen in it, which
/// shows nothing where nothing is. VoiceOver reads the two as one, "Brand, 2 chosen".
private struct FilterSheetRailEntry: View {
    let title: Text
    let chosenCount: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xxSmall) {
            title
            Badge(count: chosenCount)
        }
        .viewAccessibility(FilterSheetLook.railEntryAccessibility(title: title, chosenCount: chosenCount))
    }
}
