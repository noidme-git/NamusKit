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
    private let locale: Locale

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
        let folded = terms.map { Self.fold($0, locale: locale) }
        return words.allSatisfy { word in
            folded.contains { $0.unicodeScalars.firstRange(of: word.unicodeScalars) != nil }
        }
    }

    /// `text` without case, accents or character widths.
    private static func fold(_ text: String, locale: Locale) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }
}
