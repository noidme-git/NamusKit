import SwiftUI

/// Text with the parts a search matched in bold, such as a suggestion or a result's title: for "red sh",
/// "**Red** running **sh**oes".
///
/// The view only styles the matches it's given; it never searches, so a result is highlighted exactly as the search
/// found it. Give it the matches as ranges of character offsets, counting `Character`s as Swift does (what a person
/// sees as one letter, syllable or emoji): the shape NamusKitSearch's `HighlightedText` has, so a search result's
/// title passes straight through. For a list the app filters itself, NamusKitSearch's `SearchQuery.match(in:)` finds
/// the same matches its index would.
///
/// ```swift
/// ForEach(results) { result in
///     MatchHighlightText(result.title.text, highlights: result.title.highlights)
/// }
/// ```
///
/// The matches are drawn in the primary text colour and bold, the rest in the quieter text colour, so they show by
/// weight as well as colour. Matches may come in any order, and those that overlap or touch are drawn as one; a
/// match that runs past the end of the text is cut there, and one outside it is passed over. VoiceOver reads the text
/// as plain text. The view only draws: it writes nothing to the log, and never the text.
///
/// Don't use it to show what the person typed: it marks the matches in what was found.
///
/// - Made of: `Text` in the body text role, with the matches strongly emphasised; no other component.
/// - Used by: ``SearchSuggestionRow``, and an app's search suggestions and results.
public struct MatchHighlightText: View {
    private let text: String
    private let segments: [MatchHighlight.Segment]

    /// Creates text with the parts a search matched in bold.
    ///
    /// - Parameters:
    ///   - text: The text, shown as it is.
    ///   - highlights: The parts that matched, as ranges of character offsets in `text`; none for plain text.
    public init(_ text: String, highlights: [Range<Int>]) {
        self.text = text
        segments = MatchHighlight.segments(of: text, highlighting: highlights)
    }

    @Environment(\.resolvedTheme) private var theme

    /// The text.
    public var body: some View {
        let palette = theme.palette
        Text(MatchHighlight.attributed(segments, matched: palette.primaryText, other: palette.secondaryText))
            .textRole(.body)
            .viewAccessibility(MatchHighlight.accessibility(text: text))
    }
}

/// A text split into the parts a search matched and the parts between them, and drawn so the matches stand out.
enum MatchHighlight {
    /// What VoiceOver hears of the text: the words as they are, once, without the emphasis of the matches.
    static func accessibility(text: String) -> ViewAccessibility {
        ViewAccessibility(label: .words(.given(Text(verbatim: text))))
    }

    /// A run of the text: one that matched, or one between matches.
    struct Segment: Hashable {
        /// The run's characters.
        var text: Substring
        /// Whether the run matched.
        var isMatch: Bool
    }

    /// `text` split by `highlights`, ranges of character offsets: in order, with highlights that overlap or touch
    /// joined, one past the end cut there, and one outside the text, or empty, passed over. Worked out once, when the
    /// view is made, never in its `body`.
    static func segments(of text: String, highlighting highlights: [Range<Int>]) -> [Segment] {
        let count = text.count
        var matches: [Range<Int>] = []
        for highlight in highlights.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = max(highlight.lowerBound, 0)
            let upper = min(highlight.upperBound, count)
            guard lower < upper else { continue }
            if let last = matches.last, lower <= last.upperBound {
                matches[matches.count - 1] = last.lowerBound..<max(last.upperBound, upper)
            } else {
                matches.append(lower..<upper)
            }
        }
        var segments: [Segment] = []
        var position = text.startIndex
        var offset = 0
        for match in matches {
            let start = text.index(position, offsetBy: match.lowerBound - offset)
            let end = text.index(start, offsetBy: match.count)
            if position < start {
                segments.append(Segment(text: text[position..<start], isMatch: false))
            }
            segments.append(Segment(text: text[start..<end], isMatch: true))
            position = end
            offset = match.upperBound
        }
        if position < text.endIndex {
            segments.append(Segment(text: text[position...], isMatch: false))
        }
        return segments
    }

    /// `segments` as one string: the matches strongly emphasised and in `matched`, and the rest in `other`.
    static func attributed(_ segments: [Segment], matched: Color, other: Color) -> AttributedString {
        var attributed = AttributedString()
        for segment in segments {
            var run = AttributedString(segment.text)
            run.swiftUI.foregroundColor = segment.isMatch ? matched : other
            if segment.isMatch {
                run.inlinePresentationIntent = .stronglyEmphasized
            }
            attributed.append(run)
        }
        return attributed
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            MatchHighlightText("Red running shoes", highlights: [0..<3, 12..<14])
            MatchHighlightText("Crème brûlée", highlights: [0..<5])
            MatchHighlightText("Blue jacket", highlights: [])
        }
    }
}
