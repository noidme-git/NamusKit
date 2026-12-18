import Foundation

/// What a person typed to find something in a list the kit searches, such as ``OptionSearchList``'s options or
/// ``PeoplePicker``'s people: its words, without case, accents or character widths, so "marathi" finds "Marāthi" and
/// "ＴＡＭ" finds "Tamil".
///
/// A thing is found when its own words, such as its name in two scripts, hold every word typed, each anywhere in
/// any of them. Words are matched character code by character code rather than letter by letter, so a word typed
/// part-way through a joined letter, such as "हिन्" before the "द" that joins it, still finds "हिन्दी". While nothing
/// but spaces is typed, nothing is searched for and everything is found.
struct SearchQuery: Sendable, Equatable {
    /// The words typed, folded, in the order typed; none while only spaces are.
    let words: [String]
    /// The language the words are folded in, as a thing's words must be to be matched against them.
    let locale: Locale

    /// The query for `text`, folded as `locale`'s language folds it.
    init(_ text: String, locale: Locale) {
        self.locale = locale
        words = Self.fold(text, locale: locale)
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
    }

    /// Whether anything is searched for.
    var isSearching: Bool {
        !words.isEmpty
    }

    /// Whether a thing whose words are `terms` is found: always while nothing is searched for, and never, while
    /// something is, for a thing without words of its own.
    func finds(_ terms: [String]) -> Bool {
        guard isSearching else { return true }
        return finds(folded: terms.map { Self.fold($0, locale: locale) })
    }

    /// Whether a thing whose words, already folded in this query's language, are `folded` is found: as
    /// ``finds(_:)``, without folding them again.
    func finds(folded: [String]) -> Bool {
        guard isSearching else { return true }
        return words.allSatisfy { word in
            folded.contains { $0.unicodeScalars.firstRange(of: word.unicodeScalars) != nil }
        }
    }

    /// `text` without case, accents or character widths, as `locale`'s language folds it: the one fold, for what's
    /// typed and for the words it's matched against.
    static func fold(_ text: String, locale: Locale) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }
}

/// The words of a list's options, folded once, as ``SearchQuery`` folds what's typed: so a search of a long list
/// matches each keystroke against words folded when the options last changed, rather than folding every option's
/// words again.
///
/// Pure value code. It keeps each option's words as given, in the list's order, beside them folded, and the language
/// they were folded in. Asked for words it doesn't hold, such as those of an option the app added or changed since, or
/// in another language, it folds them then, so a search never misses an option, however late the list rebuilt it.
struct FoldedSearchTerms: Sendable {
    /// Each option's words as given, in the list's order.
    private let terms: [[String]]
    /// Each option's words, folded.
    private let folded: [[String]]
    /// The language they were folded in; nil where it holds none.
    private let locale: Locale?

    /// No option's words: every option's are folded when they're asked for.
    init() {
        self.init(terms: [], folded: [], locale: nil)
    }

    /// `terms`, each option's words in the list's order, folded as `locale`'s language folds them.
    init(_ terms: [[String]], locale: Locale) {
        self.init(
            terms: terms,
            folded: terms.map { words in words.map { SearchQuery.fold($0, locale: locale) } },
            locale: locale
        )
    }

    /// `terms` beside them `folded`, in `locale`: each option's, in the list's order.
    init(terms: [[String]], folded: [[String]], locale: Locale?) {
        self.terms = terms
        self.folded = folded
        self.locale = locale
    }

    /// `words`, the words of the option at `position`, folded in `locale`: as folded before, where it holds those
    /// words at that place in that language; else folded now.
    func folded(_ words: [String], at position: Int, in locale: Locale) -> [String] {
        guard locale == self.locale, terms.indices.contains(position), terms[position] == words else {
            return words.map { SearchQuery.fold($0, locale: locale) }
        }
        return folded[position]
    }
}
