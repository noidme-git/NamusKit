import NamusKitCore
import SwiftUI

/// What a list people search writes to the log, under "ui.option-search-list": how many options it has, each option a
/// person chooses or clears, by its place among the app's options, one that stands alone chosen, "Clear All", refusals
/// at the limit, how many are chosen, and a search that finds nothing, as every list people search writes them. Never
/// an option's words or identifier, or what was typed.
struct OptionSearchListEvents: SearchableChoiceListEvents {
    /// The category its entries carry.
    static let category = "ui.option-search-list"

    /// The log its entries go to, under the list's category.
    let log: Log

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }
}

/// A list's spacing where it's drawn: its tokens over the theme's.
struct OptionSearchListMetrics: Hashable {
    /// The space between the title, the search and the rows, and between each row's mark and its content.
    let spacing: CGFloat
    /// The space around each row's content, inside the card.
    let padding: CGFloat

    /// The metrics of a list with `tokens` in `theme`.
    init(_ tokens: OptionSearchListTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
    }
}
