import SwiftUI

/// A count of things, exact or in a short form, with the app's noun after it: "1,204", "1.2K ratings", "(1.2K)",
/// "14 bids".
///
/// The number is written as the environment's locale writes numbers, so 1,20,000 reads "1.2L" in India and
/// "120K" in the United States. The short form rounds towards zero, so it never shows more than there are:
/// 1,999 reads "1.9K". VoiceOver always reads the exact number. A count below zero reads as zero. The view only
/// draws, and writes nothing to the log.
///
/// The noun takes the form the count needs, which only a language's own plural rules can pick: give it from a key in
/// your String Catalog that varies by plural, such as "bids %lld" with "bid" for one and "bids" for other. The
/// variations needn't show the number, which the view writes before the noun.
///
/// ```swift
/// CountText(1_204, notation: .compact, isParenthesized: true) // (1.2K)
/// CountText(bids) { count in Text("bids \(count)") }          // 14 bids
/// ```
///
/// Don't use it for an amount of money: that's ``PriceText``.
///
/// - Made of: `Text` formatting the count, with the app's noun after it.
/// - Used by: a ``Chip``'s accessory, ``CallRow``, ``ChipGroup``, ``HistogramRow``, ``RatingIndicator``,
///   ``ReactionStrip``, ``SectionHeader``, and an app's ratings, bids and results.
public struct CountText: View {
    /// How a count's number is written.
    public enum Notation: Sendable, Hashable, CaseIterable {
        /// Every digit, grouped as the locale groups them: "1,204".
        case exact
        /// A short form for large counts, rounded towards zero: "1.2K", "3.4M", "1.2L".
        case compact
    }

    private let count: Int
    private let notation: Notation
    private let isParenthesized: Bool
    private let noun: ((Int) -> Text)?

    /// Creates the text of a count.
    ///
    /// - Parameters:
    ///   - count: How many there are; below zero reads as zero.
    ///   - notation: How the number is written; exact by default.
    ///   - isParenthesized: Whether the count is shown in parentheses, as beside a rating: "(1.2K)".
    ///   - noun: What's counted, in the app's words, in the form the count it's given needs. It's given the exact
    ///     count, in the short form too, and zero for a count below zero. None by default.
    public init(
        _ count: Int,
        notation: Notation = .exact,
        isParenthesized: Bool = false,
        noun: ((Int) -> Text)? = nil
    ) {
        self.count = count
        self.notation = notation
        self.isParenthesized = isParenthesized
        self.noun = noun
    }

    /// The count.
    public var body: some View {
        Self.shown(count, noun: noun, notation: notation, isParenthesized: isParenthesized)
            .monospacedDigit()
            .viewAccessibility(Self.accessibility(count, noun: noun))
    }

    /// What VoiceOver hears of a count: every digit and the noun, never the compact form or the parentheses.
    static func accessibility(_ count: Int, noun: ((Int) -> Text)?) -> ViewAccessibility {
        ViewAccessibility(label: .words(spoken(count, noun: noun)))
    }

    /// The count as it's shown.
    static func shown(_ count: Int, noun: ((Int) -> Text)?, notation: Notation, isParenthesized: Bool) -> Text {
        let exact = CountFormat.shown(count)
        let number = Text(exact, format: CountFormat.style(for: notation))
        let counted = noun.map { Self.counted(number, noun: $0(exact)) } ?? number
        return isParenthesized ? Self.parenthesized(counted) : counted
    }

    /// The count as VoiceOver reads it: every digit, and the noun.
    static func spoken(_ count: Int, noun: ((Int) -> Text)?) -> ViewAccessibility.Words {
        let exact = CountFormat.shown(count)
        let style = CountFormat.style(for: .exact)
        guard let noun else { return .formatted(exact, format: style) }
        return .given(Self.counted(Text(exact, format: style), noun: noun(exact)))
    }

    /// The count as VoiceOver reads it, as a `Text` to read among other words: every digit, and the noun.
    static func spokenText(_ count: Int, noun: ((Int) -> Text)?) -> Text {
        let exact = CountFormat.shown(count)
        let number = Text(exact, format: CountFormat.style(for: .exact))
        return noun.map { counted(number, noun: $0(exact)) } ?? number
    }

    /// "1.2K ratings".
    private static func counted(_ number: Text, noun: Text) -> Text {
        Text(
            "\(number) \(noun)",
            bundle: #bundle,
            comment: "A count, already written as the language writes numbers, then the app's noun: 1.2K ratings."
        )
    }

    /// "(1.2K)".
    private static func parenthesized(_ count: Text) -> Text {
        Text(
            "(\(count))",
            bundle: #bundle,
            comment: "A count in parentheses, as shown beside a rating, such as (1.2K)."
        )
    }
}

/// How the kit writes a count: the one owner of the rule, for every view that shows one.
enum CountFormat {
    /// The style a count is written in. SwiftUI gives it the environment's locale.
    static func style(for notation: CountText.Notation) -> IntegerFormatStyle<Int> {
        switch notation {
        case .exact: .number
        case .compact: .number.notation(.compactName).rounded(rule: .towardZero)
        }
    }

    /// The count that's shown for `count`: none below zero.
    static func shown(_ count: Int) -> Int {
        max(count, 0)
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            CountText(1_204)
            CountText(1_204, notation: .compact, isParenthesized: true)
            CountText(1_999, notation: .compact) { _ in Text(verbatim: "ratings") }
            CountText(14) { _ in Text(verbatim: "bids") }
        }
        .textRole(.secondary)
    }
}
