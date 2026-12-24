import NamusKitCore
import SwiftUI

/// What a list people search needs of an option, past what the one rule for choosing needs: the words it's found by,
/// and why it can't be chosen now, in words.
///
/// ``FilterFacet/Option`` is one, for ``OptionSearchList``; ``PeoplePicker/Person`` is one, for ``PeoplePicker``.
protocol SearchableOption: ChoosableOption where Identifier == String {
    /// The words a person may type to find it; none where no search finds it.
    var searchTerms: [String] { get }
    /// Why it can't be chosen now, shown under it and read after it, so the state shows by words as well as by its
    /// dimmed look; nil while it can be.
    var disabledReason: Text? { get }
    /// The group it shows in, under the group's heading; nil for none, as for every person a people picker offers.
    var group: FilterFacet.OptionGroup? { get }
}

extension FilterFacet.Option: SearchableOption {
    /// "Unavailable" while the app says the option can't be chosen; nil while it can be.
    var disabledReason: Text? {
        isEnabled ? nil : Text(KitWords.unavailable)
    }
}

/// One row of a list people search: an option, its place among the app's options, by which the list writes it, and the
/// run of options in its group it belongs to, which keys its section.
struct SearchableChoiceListRow<Option: SearchableOption>: Identifiable {
    /// Where the option is among the app's options, whatever the search shows.
    let index: Int
    /// The option.
    let option: Option
    /// Where the run of options it belongs to starts among the app's options: the place of the first of the options
    /// next to each other that share its group, or share none.
    let run: Int

    /// The option's identifier, which keys the row.
    var id: String {
        option.id
    }
}

/// What a list people search shows for what's typed, what its taps do, and what VoiceOver hears of it: the one place
/// for each, whichever list it is.
enum SearchableChoiceListLook {
    /// What VoiceOver hears of the list: a container named by its title, whose search and rows keep their own
    /// elements, with how many `selection` holds as its value, such as "3 chosen", where any number may be chosen and
    /// some are. Under a limit, the header's "3 of 5" says it; and one chosen alone is heard as selected in its row.
    static func accessibility(title: Text, selection: OptionSelection<String>) -> ViewAccessibility {
        let count = selection.chosen.count
        let isCounted = selection.allowsMultiple && selection.limit == nil && count > 0
        return ViewAccessibility(
            element: .container,
            label: .words(.given(title)),
            value: isCounted ? .kit(KitWords.chosen(count)) : nil
        )
    }

    /// The rows shown for `query`, in the app's order: every option that stands alone, so it can always be chosen,
    /// and each other the query finds by its search terms, matched against them as `folded` holds them, folded once,
    /// where it does. With nothing searched for, every option shows and no words are folded.
    static func rows<Option: SearchableOption>(
        _ options: [Option],
        query: SearchQuery,
        folded: FoldedSearchTerms = FoldedSearchTerms()
    ) -> [SearchableChoiceListRow<Option>] {
        rows(options) { index, option in
            option.isExclusive || !query.isSearching
                || query.finds(folded: folded.folded(option.searchTerms, at: index, in: query.locale))
        }
    }

    /// The rows of the `options` that `includes` keeps, given each one's place among them, in the app's order: each
    /// with its place and the start of its group's run, the one place rows are made.
    static func rows<Option: SearchableOption>(
        _ options: [Option],
        where includes: (Int, Option) -> Bool
    ) -> [SearchableChoiceListRow<Option>] {
        var run = 0
        return options.indices.compactMap { index in
            let option = options[index]
            if index > 0, options[index - 1].group != option.group {
                run = index
            }
            return includes(index, option) ? SearchableChoiceListRow(index: index, option: option, run: run) : nil
        }
    }

    /// Each option's search terms, in the list's order: what the list folds once, each time they change.
    static func searchTerms<Option: SearchableOption>(of options: [Option]) -> [[String]] {
        options.map(\.searchTerms)
    }

    /// How many of `options` no search can find: those that don't stand alone and have no words to be found by, none
    /// given or each only spaces, such as a person with an empty name and no other words. While anything is searched
    /// for they never show, which is the app's mistake, so the list writes a warning.
    static func unsearchableCount<Option: SearchableOption>(_ options: [Option]) -> Int {
        options.count(where: { option in
            !option.isExclusive && option.searchTerms.allSatisfy { $0.allSatisfy(\.isWhitespace) }
        })
    }

    /// Whether the list says nothing was found: while something is searched for and it finds no option but those
    /// that stand alone.
    static func findsNothing<Option>(_ rows: [SearchableChoiceListRow<Option>], query: SearchQuery) -> Bool {
        query.isSearching && rows.allSatisfy(\.option.isExclusive)
    }

    /// "3 of 5": how many are chosen of the most that may be.
    static func count(_ chosen: Int, of limit: Int) -> Text {
        KitWords.part(Text(chosen, format: .number), of: Text(limit, format: .number))
    }

    /// Whether "Clear All" shows: where several may be chosen and any are. Where one is chosen, choosing another
    /// changes it.
    static func showsClearAll(_ selection: OptionSelection<String>) -> Bool {
        selection.allowsMultiple && !selection.chosen.isEmpty
    }

    /// What "Clear All" does: clears every option chosen, and writes how many to `events`; nothing where none are.
    static func clearAll(_ selection: OptionSelection<String>, events: some SearchableChoiceListEvents) {
        let cleared = selection.removeAll()
        if cleared > 0 {
            events.cleared(count: cleared)
        }
    }

    /// What a tap on the row for option `id`, at `index` among the app's `options`, does: where one may be chosen,
    /// chooses it; where several, chooses or clears it; by the one rule for choosing among options, refused past the
    /// limit. Writes to `events` what a person did, or the refusal.
    @discardableResult
    static func toggle<Option: SearchableOption>(
        _ id: String,
        at index: Int,
        selection: OptionSelection<String>,
        options: [Option],
        events: some SearchableChoiceListEvents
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

/// What a list people search writes to the log, under its own category: how many options it has, how many no search
/// can find, each option a person chooses or clears, by its place among the app's options, one that stands alone
/// chosen, "Clear All", refusals at the limit, how many are chosen, and a search that finds nothing. Never an option's
/// words or identifier, or what was typed.
///
/// Each list declares its category, and gets these entries, the same for every list, from here.
protocol SearchableChoiceListEvents {
    /// The log its entries go to, under the list's category.
    var log: Log { get }

    /// Events written to `log`, under the list's category.
    init(log: Log)
}

extension SearchableChoiceListEvents {
    /// The list showed, with `optionCount` options.
    func shown(optionCount: Int) {
        log.notice("shown count=\(optionCount)")
    }

    /// `count` options can't be found by any search: they don't stand alone, and the app gave them no words.
    func unsearchable(count: Int) {
        log.warning("unsearchable count=\(count)")
    }

    /// A person chose the option at `index` among the app's options, or cleared it, as `isOn` says.
    func toggled(index: Int, isOn: Bool) {
        log.info("toggled index=\(index) isOn=\(isOn)")
    }

    /// A person chose the option at `index`, one that stands alone, which cleared the others.
    func exclusiveChosen(index: Int) {
        log.info("exclusiveChosen index=\(index)")
    }

    /// A person cleared every choice with "Clear All": `count` of them.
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
