import NamusKitCore
import SwiftUI

/// One row of a list people search: an option, and its place among the app's options, by which the list writes it.
struct OptionSearchListRow: Identifiable {
    /// Where the option is among the app's options, whatever the search shows.
    let index: Int
    /// The option.
    let option: FilterFacet.Option

    /// The option's identifier, which keys the row.
    var id: String {
        option.id
    }
}

/// What a list people search shows for what's typed, what its taps do, and what VoiceOver hears of it.
enum OptionSearchListLook {
    /// What VoiceOver hears of the list: a container named by its title, whose search and rows keep their own elements.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// The rows shown for `query`, in the app's order: every option that stands alone, so it can always be chosen,
    /// and each other the query finds by its search terms.
    static func rows(_ options: [FilterFacet.Option], query: SearchQuery) -> [OptionSearchListRow] {
        options.enumerated().compactMap { index, option in
            guard option.isExclusive || query.finds(option.searchTerms) else { return nil }
            return OptionSearchListRow(index: index, option: option)
        }
    }

    /// Whether the list says nothing was found: while something is searched for and it finds no option but those
    /// that stand alone.
    static func findsNothing(_ rows: [OptionSearchListRow], query: SearchQuery) -> Bool {
        query.isSearching && rows.allSatisfy(\.option.isExclusive)
    }

    /// Why `option`'s row can't be chosen: "Unavailable" while the app says it can't be, so it shows by words as well
    /// as by its dimmed look; nil while it can be.
    static func reason(_ option: FilterFacet.Option) -> Text? {
        option.isEnabled ? nil : Text(KitWords.unavailable)
    }

    /// "3 of 5": how many are chosen of the most that may be.
    static func count(_ chosen: Int, of limit: Int) -> Text {
        KitWords.part(Text(chosen, format: .number), of: Text(limit, format: .number))
    }

    /// Whether "Clear all" shows: where several may be chosen and any are. Where one is chosen, choosing another
    /// changes it.
    static func showsClearAll(_ selection: OptionSelection<String>) -> Bool {
        selection.allowsMultiple && !selection.chosen.isEmpty
    }

    /// What "Clear all" does: clears every option chosen, and writes how many to `events`; nothing where none are.
    static func clearAll(_ selection: OptionSelection<String>, events: OptionSearchListEvents) {
        let cleared = selection.removeAll()
        if cleared > 0 {
            events.cleared(count: cleared)
        }
    }

    /// What a tap on the row for option `id`, at `index` among the app's `options`, does: where one may be chosen,
    /// chooses it; where several, chooses or clears it; by the one rule for choosing among options, refused past the
    /// limit. Writes to `events` what a person did, or the refusal.
    @discardableResult
    static func toggle(
        _ id: String,
        at index: Int,
        selection: OptionSelection<String>,
        options: [FilterFacet.Option],
        events: OptionSearchListEvents
    ) -> OptionSelection<String>.Outcome {
        let isOn = !selection.allowsMultiple || !selection.chosen.contains(id)
        let outcome = selection.set(id, isOn: isOn, options: options)
        switch outcome {
        case .changed:
            if isOn, options.first(where: { $0.id == id })?.isExclusive == true {
                events.exclusiveChosen(index: index)
            } else {
                events.toggled(index: index, isOn: isOn)
            }
        case .refused(let limit):
            events.limitReached(limit)
        case .unchanged:
            break
        }
        return outcome
    }
}

/// What a list people search writes to the log, under "ui.option-search-list": how many options it has, each option a
/// person chooses or clears, by its place among the app's options, one that stands alone chosen, "Clear all", refusals
/// at the limit, how many are chosen, and a search that finds nothing. Never an option's words or identifier, or what
/// was typed.
struct OptionSearchListEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.option-search-list"

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list showed, with `optionCount` options.
    func shown(optionCount: Int) {
        log.notice("shown count=\(optionCount)")
    }

    /// A person chose the option at `index` among the app's options, or cleared it, as `isOn` says.
    func toggled(index: Int, isOn: Bool) {
        log.info("toggled index=\(index) isOn=\(isOn)")
    }

    /// A person chose the option at `index`, one that stands alone, which cleared the others.
    func exclusiveChosen(index: Int) {
        log.info("exclusiveChosen index=\(index)")
    }

    /// A person cleared every choice with "Clear all": `count` of them.
    func cleared(count: Int) {
        log.info("cleared count=\(count)")
    }

    /// A tap was refused: `limit` options are chosen already.
    func limitReached(_ limit: Int) {
        log.warning("limitReached limit=\(limit)")
    }

    /// How many options are chosen, by a person or by the app, after a change.
    func chosenCount(_ count: Int) {
        log.debug("chosenCount count=\(count)")
    }

    /// A search found no option but those that stand alone.
    func nothingFound() {
        log.debug("nothingFound")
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
