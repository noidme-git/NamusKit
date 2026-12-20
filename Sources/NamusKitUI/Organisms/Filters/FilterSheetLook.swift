import NamusKitCore
import SwiftUI

/// What a filter sheet's main button says and allows, and what applying, clearing and a new count do.
enum FilterSheetLook {
    /// What the main button says: "Show 128 results", in the plural that fits the count; "Show results" while the app
    /// counts.
    static func showTitle(resultCount: Int?) -> LocalizedStringResource {
        guard let resultCount else {
            return LocalizedStringResource(
                "Show results",
                bundle: #bundle,
                comment: """
                    The main button of a sheet of filters, while the app counts what the chosen filters find: it \
                    applies the filters and closes the sheet.
                    """
            )
        }
        return LocalizedStringResource(
            "Show \(resultCount) results",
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

    /// What Clear all does: empties `selection`, and writes it.
    static func clearAll(_ selection: inout FilterSelection, events: FilterSheetEvents) {
        selection.removeAll()
        events.clearedAll()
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
/// choice applied and cleared; each count; and a choice that finds nothing. Never the titles or what's chosen.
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

    /// A person cleared every facet.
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
