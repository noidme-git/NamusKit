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
