import SwiftUI

/// Text with the parts a search matched in bold, such as a suggestion or a result's title: for "red sh",
/// "**Red** running **sh**oes".
///
/// The view only styles the matches it's given; it never searches, so a result is highlighted as the search found it.
/// Give it the matches as ranges of character offsets, counting `Character`s as Swift does (what a person sees as one
/// letter, syllable or emoji): the shape NamusKitSearch's `HighlightedText` has, so a search result's title passes
/// straight through. For a list the app filters itself, NamusKitSearch's `SearchQuery.match(in:)` finds the same
/// matches its index would.
///
/// ```swift
/// ForEach(results) { result in
///     MatchHighlightText(result.title.text, highlights: result.title.highlights)
/// }
/// ```
///
/// The matches are drawn in the primary text colour and bold, the rest in the quieter text colour, so they show by
/// weight as well as colour. Matches may come in any order, and those that overlap or touch are drawn as one; a
/// match that runs past the end of the text is cut there, and one outside it is passed over. Where a virama joins
/// consonants Swift counts as two characters into one shape, a match that starts or ends between them takes in the
/// whole shape, so no shape is drawn half in bold: Tamil's "க்ஷ" and "ஸ்ரீ", the consonants Kannada, Khmer and Myanmar
/// stack, and those a zero-width joiner after the virama joins, as Sinhala writes its conjuncts. Elsewhere a match
/// keeps its ends, as it does where a virama shows between consonants drawn apart. VoiceOver reads the text as plain
/// text. The view only draws: it writes nothing to the log, and never the text.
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
    /// joined, one past the end cut there, and one outside the text, or empty, passed over; and one that starts or ends
    /// between characters a virama joins into one shape (`joinsIntoOneShape`) taking in the whole shape. Worked out
    /// once, when the view is made, never in its `body`.
    static func segments(of text: String, highlighting highlights: [Range<Int>]) -> [Segment] {
        let characters = Array(text)
        var matches: [Range<Int>] = []
        for highlight in highlights.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = max(highlight.lowerBound, 0)
            let upper = min(highlight.upperBound, characters.count)
            guard lower < upper else { continue }
            let whole = shapeStart(at: lower, in: characters)..<shapeEnd(at: upper, in: characters)
            if let last = matches.last, whole.lowerBound <= last.upperBound {
                matches[matches.count - 1] = last.lowerBound..<max(last.upperBound, whole.upperBound)
            } else {
                matches.append(whole)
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

    /// The offset where the shape the character at `offset` is drawn in starts: `offset`, or before it while a virama
    /// joins the character before to it.
    private static func shapeStart(at offset: Int, in characters: [Character]) -> Int {
        var start = offset
        while start > 0, joinsIntoOneShape(characters[start - 1], characters[start]) {
            start -= 1
        }
        return start
    }

    /// The offset where the shape the character before `offset` is drawn in ends: `offset`, or after it while a virama
    /// joins the character before to the one after.
    private static func shapeEnd(at offset: Int, in characters: [Character]) -> Int {
        var end = offset
        while end > 0, end < characters.count, joinsIntoOneShape(characters[end - 1], characters[end]) {
            end += 1
        }
        return end
    }

    /// Whether `before`, ending in a virama, and the letter `after` it are drawn as one shape, though Swift counts them
    /// as two characters, as it does wherever Unicode's rules for characters don't join consonants. Joining is named
    /// script by script, and a script not named keeps a match's ends. They join where a zero-width joiner after the
    /// virama asks for it, as Sinhala writes its conjuncts; after a virama that joins the next consonant in every
    /// word: Kannada's, Khmer's coeng and Myanmar's stacking one; and in Tamil's two conjuncts, "க்ஷ" and "ஸ்ரீ". A
    /// virama that shows keeps the consonants apart, as Tamil's does elsewhere, and Myanmar's asat and Sinhala's virama
    /// without a joiner always do; so does a zero-width non-joiner after any virama.
    private static func joinsIntoOneShape(_ before: Character, _ after: Character) -> Bool {
        var scalars = Array(before.unicodeScalars)
        let asksToJoin = scalars.last == zeroWidthJoiner
        if asksToJoin {
            scalars.removeLast()
        }
        guard after.isLetter, let virama = scalars.last, virama.properties.canonicalCombiningClass == .virama else {
            return false
        }
        if asksToJoin || joiningViramas.contains(virama) {
            return true
        }
        guard virama == tamilVirama else { return false }
        let consonant = scalars.dropLast().last
        return tamilConjuncts.contains { conjunct in
            conjunct.consonant == consonant && after.unicodeScalars.starts(with: conjunct.after.unicodeScalars)
        }
    }

    /// The zero-width joiner, which asks for the consonants on either side of it to be drawn as one shape.
    private static let zeroWidthJoiner: Unicode.Scalar = "\u{200D}"

    /// The viramas that join the consonant after them to the one before in every word, in scripts whose consonants
    /// Swift counts apart: Kannada's virama, Khmer's coeng and Myanmar's stacking virama, not its asat, which shows.
    private static let joiningViramas: Set<Unicode.Scalar> = ["\u{0CCD}", "\u{17D2}", "\u{1039}"]

    /// Tamil's virama, the pulli.
    private static let tamilVirama: Unicode.Scalar = "\u{0BCD}"

    /// The consonants Tamil joins with its virama into one shape: each as the consonant before the virama and the
    /// letters after it. "க்ஷ", and "ஸ்ரீ" written with either of Tamil's two letters for its first sound.
    private static let tamilConjuncts: [(consonant: Unicode.Scalar, after: String)] = [
        ("\u{0B95}", "\u{0BB7}"),
        ("\u{0BB8}", "\u{0BB0}\u{0BC0}"),
        ("\u{0BB6}", "\u{0BB0}\u{0BC0}")
    ]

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
