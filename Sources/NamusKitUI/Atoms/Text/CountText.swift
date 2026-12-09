import SwiftUI

/// A count of things, exact or in a short form, with the app's noun after it: "1,204", "1.2K ratings", "(1.2K)",
/// "14 bids".
///
/// The number is written as the environment's locale writes numbers, so 1,20,000 reads "1.2L" in India and
/// "120K" in the United States. The short form rounds towards zero, so it never shows more than there are:
/// 1,999 reads "1.9K". VoiceOver always reads the exact number. A count below zero reads as zero. The view only
/// draws, and writes nothing to the log.
///
/// ```swift
/// CountText(1_204, notation: .compact, isParenthesized: true)       // (1.2K)
/// CountText(bids, noun: bids == 1 ? Text("bid") : Text("bids"))      // 14 bids
/// ```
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
    private let noun: Text?
    private let isParenthesized: Bool

    /// Creates the text of a count.
    ///
    /// - Parameters:
    ///   - count: How many there are; below zero reads as zero.
    ///   - noun: What's counted, in the app's words and in the form the count takes, such as `Text("ratings")`;
    ///     none by default.
    ///   - notation: How the number is written; exact by default.
    ///   - isParenthesized: Whether the count is shown in parentheses, as beside a rating: "(1.2K)".
    public init(_ count: Int, noun: Text? = nil, notation: Notation = .exact, isParenthesized: Bool = false) {
        self.count = count
        self.notation = notation
        self.noun = noun
        self.isParenthesized = isParenthesized
    }

    /// The count.
    public var body: some View {
        Self.shown(count, noun: noun, notation: notation, isParenthesized: isParenthesized)
            .monospacedDigit()
            .accessibilityLabel(Self.spoken(count, noun: noun))
    }

    /// The count as it's shown.
    static func shown(_ count: Int, noun: Text?, notation: Notation, isParenthesized: Bool) -> Text {
        let number = Text(CountFormat.shown(count), format: CountFormat.style(for: notation))
        let counted = noun.map { Self.counted(number, noun: $0) } ?? number
        return isParenthesized ? Self.parenthesized(counted) : counted
    }

    /// The count as VoiceOver reads it: every digit, and the noun.
    static func spoken(_ count: Int, noun: Text?) -> Text {
        let number = Text(CountFormat.shown(count), format: CountFormat.style(for: .exact))
        return noun.map { Self.counted(number, noun: $0) } ?? number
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
    EveryThemePreview {
        VStack(alignment: .leading) {
            CountText(1_204)
            CountText(1_204, notation: .compact, isParenthesized: true)
            CountText(1_999, noun: Text(verbatim: "ratings"), notation: .compact)
            CountText(14, noun: Text(verbatim: "bids"))
        }
        .textRole(.secondary)
    }
}
