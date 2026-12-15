import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct MatchHighlightTextTests {
    /// The runs of `text` split by `highlights`, with a "*" before each that matched.
    static func runs(_ text: String, _ highlights: [Range<Int>]) -> [String] {
        MatchHighlight.segments(of: text, highlighting: highlights).map { ($0.isMatch ? "*" : "") + $0.text }
    }

    @Test("The text is split into the matches it's given and the runs between them")
    func split() {
        #expect(Self.runs("Red running shoes", [0..<3, 12..<14]) == ["*Red", " running ", "*sh", "oes"])
        #expect(Self.runs("Red running shoes", [4..<11]) == ["Red ", "*running", " shoes"])
        #expect(Self.runs("Red", [0..<3]) == ["*Red"])
    }

    @Test("Without matches the text is one run, and empty text has none")
    func noMatches() {
        #expect(Self.runs("Blue jacket", []) == ["Blue jacket"])
        #expect(Self.runs("", [0..<2]).isEmpty)
    }

    @Test("Matches in any order, overlapping or touching, are drawn in order and as one")
    func joined() {
        #expect(Self.runs("abcdef", [3..<5, 0..<2, 1..<3]) == ["*abcde", "f"])
        #expect(Self.runs("abcdef", [0..<2, 2..<4]) == ["*abcd", "ef"])
    }

    @Test("A match past the end is cut there, and one outside the text or empty is passed over")
    func outOfRange() {
        #expect(Self.runs("abc", [1..<9]) == ["a", "*bc"])
        #expect(Self.runs("abc", [5..<9, 2..<2]) == ["abc"])
        #expect(Self.runs("abc", [-2..<1]) == ["*a", "bc"])
    }

    /// A search's offsets count characters as Swift does, so an emoji built of several scalars is one.
    @Test("Offsets count what a person sees as one character")
    func characters() {
        #expect(Self.runs("👩‍💻 Team", [0..<1]) == ["*👩‍💻", " Team"])
        #expect(Self.runs("Crème brûlée", [6..<9]) == ["Crème ", "*brû", "lée"])
    }

    /// Swift counts a consonant and its virama as a character of their own where Unicode doesn't join them to the next
    /// consonant, as in Tamil, Kannada, Khmer, Myanmar and Sinhala, so a match counted in characters could end between
    /// consonants drawn as one shape and draw the shape in two weights. Hindi's and Telugu's conjuncts are one
    /// character to Swift, and stay whole.
    @Test("A match that starts or ends inside consonants a virama joins into one shape takes in the whole shape")
    func clusters() {
        #expect(Self.runs("க்ஷேமம்", [0..<1]) == ["*க்ஷே", "மம்"])
        #expect(Self.runs("க்ஷேமம்", [1..<3]) == ["*க்ஷேம", "ம்"])
        #expect(Self.runs("ஸ்ரீமதி", [0..<1]) == ["*ஸ்ரீ", "மதி"])
        #expect(Self.runs("க்ஷேமம்", [0..<1, 1..<2]) == ["*க்ஷே", "மம்"])
        #expect(Self.runs("क्षमा", [0..<1]) == ["*क्ष", "मा"])
        #expect(Self.runs("स्त्री", [0..<1]) == ["*स्त्री"])
        #expect(Self.runs("क्\u{200D}षमा", [0..<1]) == ["*क्\u{200D}ष", "मा"])
        #expect(Self.runs("క్షమ", [0..<1]) == ["*క్ష", "మ"])
        // Kannada's virama, Khmer's coeng and Myanmar's stacking virama join the next consonant in every word.
        #expect(Self.runs("ಕ್ಷಮೆ", [0..<1]) == ["*ಕ್ಷ", "ಮೆ"])
        #expect(Self.runs("ಕ್ಷಮೆ", [1..<2]) == ["*ಕ್ಷ", "ಮೆ"])
        #expect(Self.runs("ក្សត្រ", [0..<1]) == ["*ក្ស", "ត្រ"])
        #expect(Self.runs("မန္တလေး", [0..<2]) == ["*မန္တ", "လေး"])
        // A zero-width joiner after a virama asks for the join, as Sinhala writes its conjuncts.
        #expect(Self.runs("ශ්\u{200D}රී", [0..<1]) == ["*ශ්\u{200D}රී"])
    }

    @Test("A match keeps its ends beside a virama that shows, between consonants or at a word's end")
    func clusterEnds() {
        // Tamil draws its other consonants apart, each with its virama showing.
        #expect(Self.runs("வந்தார்", [0..<2]) == ["*வந்", "தார்"])
        #expect(Self.runs("அவர் வந்தார்", [0..<3]) == ["*அவர்", " வந்தார்"])
        #expect(Self.runs("షన్\u{200C}లు", [0..<2]) == ["*షన్\u{200C}", "లు"])
        // So do Myanmar's asat and Sinhala's virama without a joiner, where a match ends and where it starts.
        #expect(Self.runs("မြန်မာ", [0..<2]) == ["*မြန်", "မာ"])
        #expect(Self.runs("မြန်မာ", [2..<4]) == ["မြန်", "*မာ"])
        #expect(Self.runs("පුස්තකාලය", [0..<2]) == ["*පුස්", "තකාලය"])
        #expect(Self.runs("පුස්තකාලය", [2..<6]) == ["පුස්", "*තකාලය"])
    }

    @Test("The matched parts are strongly emphasised and the rest isn't")
    func attributed() {
        let segments = MatchHighlight.segments(of: "Red running shoes", highlighting: [0..<3, 12..<14])
        let attributed = MatchHighlight.attributed(segments, matched: .primary, other: .secondary)
        let emphasised = attributed.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(attributed[$0.range].characters) }
        #expect(emphasised == ["Red", "sh"])
        #expect(String(attributed.characters) == "Red running shoes")
    }
}

@MainActor
struct MatchHighlightAccessibilityTests {
    @Test("VoiceOver reads the words once, as they are, whatever is highlighted")
    func reading() {
        let accessibility = MatchHighlight.accessibility(text: "Red running shoes")
        #expect(accessibility.label == .words(.given(Text(verbatim: "Red running shoes"))))
    }
}
