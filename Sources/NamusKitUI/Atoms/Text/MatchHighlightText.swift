import SwiftUI

/// A search suggestion with the part that matches what the person typed in bold: for "red sh", "**Red** running
/// **sh**oes".
///
/// Each word typed matches where a word of the suggestion starts with it, ignoring case and accents, so "creme"
/// matches "Crème"; a typed word with a hyphen or an apostrophe can match across the suggestion's words. The match
/// is drawn in the primary text colour and bold, the rest in the quieter text colour, so it shows by weight as well
/// as colour. VoiceOver reads the suggestion as plain text. The view only draws: it writes nothing to the log, and
/// never the suggestion or what was typed.
///
/// ```swift
/// ForEach(suggestions, id: \.self) { suggestion in
///     MatchHighlightText(suggestion, matching: query)
/// }
/// ```
public struct MatchHighlightText: View {
    private let text: String
    private let query: String

    /// Creates a suggestion with its match in bold.
    ///
    /// - Parameters:
    ///   - text: The suggestion, shown as it is.
    ///   - query: What the person typed; empty for no match.
    public init(_ text: String, matching query: String) {
        self.text = text
        self.query = query
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    /// The suggestion.
    public var body: some View {
        let palette = theme.palette
        Text(MatchHighlight.attributed(
            text,
            highlighting: MatchHighlight.ranges(in: text, matching: query, locale: locale),
            matched: palette.primaryText,
            other: palette.secondaryText
        ))
        .textRole(.body)
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// Where a suggestion matches what was typed, and the suggestion with those parts marked.
enum MatchHighlight {
    /// The parts of `text` that match `query`: for each word of `text`, the longest typed word it starts with,
    /// ignoring case and accents. Overlapping parts are joined, and the parts are in order.
    static func ranges(in text: String, matching query: String, locale: Locale) -> [Range<String.Index>] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return [] }
        var matches: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { _, word, _, _ in
            let rest = word.lowerBound..<text.endIndex
            let longest = terms
                .compactMap { term in
                    text.range(
                        of: term,
                        options: [.anchored, .caseInsensitive, .diacriticInsensitive],
                        range: rest,
                        locale: locale
                    )
                }
                .max { $0.upperBound < $1.upperBound }
            if let longest {
                matches.append(longest)
            }
        }
        return joined(matches)
    }

    /// `ranges`, in order, with those that overlap or touch joined into one.
    static func joined(_ ranges: [Range<String.Index>]) -> [Range<String.Index>] {
        var joined: [Range<String.Index>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = joined.last, range.lowerBound <= last.upperBound {
                joined[joined.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                joined.append(range)
            }
        }
        return joined
    }

    /// `text` with the parts in `ranges` strongly emphasised and in `matched`, and the rest in `other`.
    static func attributed(
        _ text: String,
        highlighting ranges: [Range<String.Index>],
        matched: Color,
        other: Color
    ) -> AttributedString {
        var attributed = AttributedString(text)
        attributed.swiftUI.foregroundColor = other
        for range in ranges {
            guard let marked = Range(range, in: attributed) else { continue }
            attributed[marked].swiftUI.foregroundColor = matched
            attributed[marked].inlinePresentationIntent = .stronglyEmphasized
        }
        return attributed
    }
}

#Preview {
    EveryThemePreview {
        VStack(alignment: .leading) {
            MatchHighlightText("Red running shoes", matching: "red sh")
            MatchHighlightText("Crème brûlée", matching: "creme")
            MatchHighlightText("Blue jacket", matching: "")
        }
    }
}
