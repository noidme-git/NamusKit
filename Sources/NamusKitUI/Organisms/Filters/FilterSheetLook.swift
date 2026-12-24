import NamusKitCore
import SwiftUI

/// What a filter sheet's main button says and allows, what applying, clearing and a new count do, and, in two panes,
/// which facet is open and what its entry in the rail says.
enum FilterSheetLook {
    /// What the main button says: "Show 128 Results", in the plural that fits the count; "Show Results" while the app
    /// counts.
    static func showTitle(resultCount: Int?) -> LocalizedStringResource {
        guard let resultCount else {
            return LocalizedStringResource(
                "Show Results",
                bundle: #bundle,
                comment: """
                    The main button of a sheet of filters, while the app counts what the chosen filters find: it \
                    applies the filters and closes the sheet.
                    """
            )
        }
        return LocalizedStringResource(
            "Show \(resultCount) Results",
            bundle: #bundle,
            comment: """
                The main button of a sheet of filters: how many results the chosen filters find, such as Show 128 \
                results; it applies the filters and closes the sheet.
                """
        )
    }

    /// Whether the main button can be tapped: not while the choice finds nothing.
    static func canApply(resultCount: Int?) -> Bool {
        resultCount != 0
    }

    /// What the main button does before the sheet closes: writes how many facets have a choice in `selection`, then
    /// runs `onApply`.
    static func apply(_ selection: FilterSelection, events: FilterSheetEvents, onApply: () -> Void) {
        events.applied(facetCount: selection.appliedCount)
        onApply()
    }

    /// What Clear All does: clears each of the sheet's `facets` in `selection`, and writes it. A facet the sheet
    /// doesn't show keeps its choice, as where a quick chip opens it with one facet of the list's.
    static func clearAll(_ selection: inout FilterSelection, facets: [FilterFacet], events: FilterSheetEvents) {
        for facet in facets {
            selection.set(nil, for: facet)
        }
        events.clearedAll()
    }

    /// Whether Clear All can be tapped: while any of the sheet's `facets` has a choice in `selection`.
    static func canClear(_ selection: FilterSelection, facets: [FilterFacet]) -> Bool {
        facets.contains { selection.choice(for: $0) != nil }
    }

    /// Whether the facets show in two panes: where the app's `style` asks for them, the text leaves room, and there
    /// are `facetCount` of two or more to choose between in the rail.
    static func showsPanes(_ style: FilterSheetStyle, facetCount: Int, stacksContent: Bool) -> Bool {
        style.isPanes && !stacksContent && facetCount > 1
    }

    /// How many of `facet`'s choices are made in `selection`, as its entry in the rail counts them: each option chosen,
    /// or one for a range, a least rating or a switch turned on; none while it's unfiltered.
    static func chosenCount(in selection: FilterSelection, facet: FilterFacet) -> Int {
        switch selection.choice(for: facet) {
        case .options(let chosen): chosen.count
        case .range, .toggledOn, .minimumRating: 1
        case nil: 0
        }
    }

    /// The facet whose options show in two panes: the one opened in the rail, `id`, while the sheet offers it, else
    /// the first, as the sheet opens or once the app takes the opened one away; nil where there are no facets.
    static func openFacet(_ id: FilterFacet.ID?, in facets: [FilterFacet]) -> FilterFacet? {
        facets.first { $0.id == id } ?? facets.first
    }

    /// A person opened the facet `id` in the rail: written to `events` by its place among `facets`. Returns the
    /// identifier to keep open; nil for one the sheet doesn't offer, which changes nothing.
    static func open(_ id: FilterFacet.ID, in facets: [FilterFacet], events: FilterSheetEvents) -> FilterFacet.ID? {
        guard let index = facets.firstIndex(where: { $0.id == id }) else { return nil }
        events.facetOpened(index: index)
        return id
    }

    /// What VoiceOver hears of a facet's entry in the rail, as one element: its `title`, then how many of its choices
    /// are made, "Brand, 2 chosen", where any are. Voice Control answers to the `title` alone, as the rail shows it and
    /// people say it, as a chip group's counted chips do.
    static func railEntryAccessibility(title: Text, chosenCount: Int) -> ViewAccessibility {
        let counted = chosenCount > 0 ? SpokenList.joined([title, Text(KitWords.chosen(chosenCount))]) : nil
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(counted ?? title)),
            inputLabels: counted == nil ? [] : [.given(title)]
        )
    }

    /// The sheet opened with the app's count at `count`, or it changed to it: written, with a warning where the choice
    /// finds nothing; nothing while it counts.
    static func countChanged(to count: Int?, events: FilterSheetEvents) {
        guard let count else { return }
        events.resultCount(count)
        if count == 0 {
            events.zeroResults()
        }
    }
}

/// What a filter sheet writes to the log, under "ui.filter-sheet": its showing, with how many facets it offers; the
/// choice applied and cleared; each facet opened in two panes, by its place; each count; and a choice that finds
/// nothing. Never the titles or what's chosen.
struct FilterSheetEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.filter-sheet"

    /// Events written to `log`, under the sheet's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The sheet appeared, offering `facetCount` facets.
    func appeared(_ facetCount: Int) {
        log.notice("appeared facets=\(facetCount)")
    }

    /// The facets offered changed to `facetCount` while it showed.
    func changed(_ facetCount: Int) {
        log.notice("changed facets=\(facetCount)")
    }

    /// The sheet went: applied, closed, or swiped away.
    func disappeared() {
        log.notice("disappeared")
    }

    /// A person applied the choice, with `facetCount` facets chosen in.
    func applied(facetCount: Int) {
        log.info("applied facets=\(facetCount)")
    }

    /// A person opened the facet at `index` in the rail, in two panes.
    func facetOpened(index: Int) {
        log.info("facetOpened index=\(index)")
    }

    /// A person cleared the sheet's facets.
    func clearedAll() {
        log.info("clearedAll")
    }

    /// The app counted `count` results for the choice, as the sheet opened or since.
    func resultCount(_ count: Int) {
        log.debug("resultCount count=\(count)")
    }

    /// The choice finds nothing.
    func zeroResults() {
        log.warning("zeroResults")
    }
}

/// A filter sheet's padding and spacing where it's drawn: its tokens over the theme's, at the density there.
struct FilterSheetMetrics: Hashable {
    /// The space around its facets.
    let padding: CGFloat
    /// The space between its facets.
    let spacing: CGFloat

    /// The metrics of a sheet with `tokens` in `theme`.
    init(_ tokens: FilterSheetTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.large)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)
    }
}
