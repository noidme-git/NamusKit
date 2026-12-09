import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct MatchHighlightTextTests {
    static let english = Locale(identifier: "en_US")

    /// The parts of `text` that match `query`, as strings.
    static func matches(_ text: String, _ query: String) -> [String] {
        MatchHighlight.ranges(in: text, matching: query, locale: english).map { String(text[$0]) }
    }

    @Test("Each typed word matches where a word of the suggestion starts with it", arguments: [
        ("Red running shoes", "red sh", ["Red", "sh"]),
        ("Shoe shoes", "shoe", ["Shoe", "shoe"]),
        ("Red running", "r ru", ["R", "ru"]),
        ("Running", "unning", [])
    ])
    func wordStarts(text: String, query: String, matched: [String]) {
        #expect(Self.matches(text, query) == matched)
    }

    @Test("Case and accents don't stop a match")
    func caseAndAccents() {
        #expect(Self.matches("Crème brûlée", "creme BRU") == ["Crème", "brû"])
    }

    @Test("A typed word with a hyphen matches across the suggestion's words, as one part")
    func acrossWords() {
        #expect(Self.matches("Cotton T-Shirt", "t-shirt") == ["T-Shirt"])
        #expect(Self.matches("T-Shirt", "t-shirt shirt") == ["T-Shirt"])
    }

    @Test("Nothing typed matches nothing", arguments: ["", "   "])
    func emptyQuery(query: String) {
        #expect(Self.matches("Blue jacket", query).isEmpty)
    }

    @Test("Parts that overlap or touch are joined, in order")
    func joined() {
        let text = "abcdef"
        let index = { (offset: Int) in text.index(text.startIndex, offsetBy: offset) }
        let joined = MatchHighlight.joined([index(3)..<index(5), index(0)..<index(2), index(1)..<index(3)])
        #expect(joined == [index(0)..<index(5)])
    }

    @Test("The matched parts are strongly emphasised and the rest isn't")
    func attributed() {
        let text = "Red running shoes"
        let ranges = MatchHighlight.ranges(in: text, matching: "red sh", locale: Self.english)
        let attributed = MatchHighlight.attributed(text, highlighting: ranges, matched: .primary, other: .secondary)
        let emphasised = attributed.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(attributed[$0.range].characters) }
        #expect(emphasised == ["Red", "sh"])
        #expect(String(attributed.characters) == text)
    }
}
