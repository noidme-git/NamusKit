import Foundation
import Testing
@testable import NamusKitSearch

/// How results mark what matched: whole titles, and snippets of bodies.
struct HighlightedTextTests {
    private func title(_ text: String, _ query: String) -> HighlightedText {
        HighlightedText(text, highlighting: SearchTerms(parsing: query))
    }

    private func snippet(_ text: String, _ query: String, length: Int = 120) -> HighlightedText {
        HighlightedText(excerptOf: text, highlighting: SearchTerms(parsing: query), length: length)
    }

    // MARK: - Whole text

    @Test func theWordsThatMatchAreHighlighted() {
        let text = title("Meet at the north gateway", "gate nor")
        #expect(text.text == "Meet at the north gateway")
        #expect(text.highlights == [12..<17, 18..<25])
        #expect(highlighted(text) == ["north", "gateway"])
    }

    @Test func offsetsCountCharactersAsPeopleSeeThem() {
        let text = title("🎉 नमस्ते Alice 👍🏽 alice", "alice नम 👍")
        #expect(highlighted(text) == ["नमस्ते", "Alice", "👍🏽", "alice"])
        // An emoji, and a syllable with its vowel sign, are one character each.
        #expect(title("🎉 party", "party").highlights == [2..<7])
        #expect(title("स्ते party", "party").highlights == [2..<7])
    }

    @Test func aPhraseIsHighlightedWithTheSpaceInsideIt() {
        #expect(highlighted(title("by the north  gate", "\"north gate\"")) == ["north  gate"])
    }

    @Test func textThatDoesntMatchHasNoHighlights() {
        #expect(title("Meet at the gate", "lake").highlights.isEmpty)
        #expect(title("", "lake") == HighlightedText(text: ""))
    }

    @Test func accentsAndIndianSpellingsAreHighlightedAsTyped() {
        #expect(highlighted(title("Un café à Paris", "CAFE")) == ["café"])
        #expect(highlighted(title("कल हिन्दी में", "हिंदी")) == ["हिन्दी"])
        #expect(highlighted(title("ఈ రోజు నమస్\u{200C}కారం", "నమస్కా")) == ["నమస్\u{200C}కారం"])
    }

    // MARK: - Snippets

    @Test func aSnippetStartsAFewWordsBeforeAMatchFarIntoTheText() {
        let long = "We walked all the way around the lake and then past the old market before we finally found "
            + "the north gate"
        let text = snippet(long, "gate")
        #expect(text.text == "…found the north gate")
        #expect(highlighted(text) == ["gate"])
        #expect(text.highlights == [17..<21])
    }

    @Test func aSnippetStartsAtTheStartWhenTheMatchIsNear() {
        let text = snippet("Meet at the\nnorth gate", "gate")
        #expect(text.text == "Meet at the north gate")
        #expect(highlighted(text) == ["gate"])
    }

    @Test func spacesAndLineBreaksBecomeOneSpace() {
        let text = snippet("  Meet\n\n at   the\tgate  \n", "at gate")
        #expect(text.text == "Meet at the gate")
        #expect(highlighted(text) == ["at", "gate"])
    }

    @Test func aLongSnippetEndsAtAWordWithAnEllipsis() {
        let text = snippet("gate one two three four five six seven eight nine ten", "gate", length: 20)
        #expect(text.text == "gate one two three…")
        #expect(text.text.count <= 20)
        #expect(highlighted(text) == ["gate"])
    }

    @Test func aWordLongerThanTheSnippetIsCut() {
        let text = snippet("gate supercalifragilisticexpialidocious", "super", length: 12)
        #expect(text.text.count <= 12)
        #expect(text.text.hasSuffix("…"))
        #expect(text.text == "…supercalif…")
        #expect(highlighted(text) == ["supercalif"])
    }

    @Test func aSnippetCanStartAndEndWithEllipses() {
        let words = (1...60).map { "word\($0)" }.joined(separator: " ")
        let text = snippet(words, "word30", length: 40)
        #expect(text.text.hasPrefix("…"))
        #expect(text.text.hasSuffix("…"))
        #expect(text.text.count <= 40)
        #expect(highlighted(text) == ["word30"])
    }

    @Test func withoutAMatchASnippetIsTheStartOfTheText() {
        let text = snippet("Meet at the north gate", "lake")
        #expect(text.text == "Meet at the north gate")
        #expect(text.highlights.isEmpty)
    }

    @Test(arguments: 1...6)
    func aSnippetNeverHoldsMoreThanItsLengthFromThreeUp(length: Int) {
        let words = (1...30).map { "word\($0)" }.joined(separator: " ")
        let text = snippet(words, "word20", length: length)
        #expect(text.text.count <= max(3, length))
        #expect(text.highlights.allSatisfy { $0.upperBound <= text.text.count })
    }

    @Test func aSnippetOfNoLengthIsEmpty() {
        #expect(snippet("Meet at the gate", "gate", length: 0) == HighlightedText(text: ""))
        #expect(snippet("", "gate") == HighlightedText(text: ""))
        #expect(snippet(" \n ", "gate") == HighlightedText(text: ""))
    }

    @Test func aSnippetInAnIndianScriptHighlightsWholeWords() {
        let text = snippet("நாளை வருவேன், க\u{0BC6}\u{0BBE}ண்டு வா", "கொண்")
        #expect(highlighted(text) == ["க\u{0BC6}\u{0BBE}ண்டு"])
    }
    // MARK: - Matching text in memory

    @Test func aQueryMatchesTextAsTheIndexMatchesADocument() throws {
        let query = SearchQuery("nor GAT")
        let match = try #require(query.match(in: "Meet at the North gate"))
        #expect(highlighted(match) == ["North", "gate"])
        #expect(query.match(in: "the north side") == nil)
        #expect(SearchQuery("ate").match(in: "gate") == nil)
        #expect(SearchQuery("हिन").match(in: "कल हिन्दी में").map(highlighted) == ["हिन्दी"])
    }

    @Test func aQueryWithNothingToSearchForMatchesNoText() {
        #expect(SearchQuery("  ?! ").match(in: "anything at all") == nil)
        #expect(SearchQuery("gate").match(in: "") == nil)
    }

    // MARK: - Attributed strings

    @Test func theHighlightsGetTheAttributes() {
        var bold = AttributeContainer()
        bold.inlinePresentationIntent = .stronglyEmphasized
        let text = HighlightedText(text: "👍🏽 the gate", highlights: [0..<1, 6..<10])
        let styled = text.attributedString(highlightedWith: bold)
        #expect(String(styled.characters) == "👍🏽 the gate")
        let emphasized = styled.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(styled[$0.range].characters) }
        #expect(emphasized == ["👍🏽", "gate"])
    }

    @Test func aHighlightOutsideTheTextIsPassedOver() {
        var bold = AttributeContainer()
        bold.inlinePresentationIntent = .stronglyEmphasized
        let text = HighlightedText(text: "gate", highlights: [-2..<1, 2..<9, 7..<9])
        let styled = text.attributedString(highlightedWith: bold)
        let emphasized = styled.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(styled[$0.range].characters) }
        #expect(emphasized == ["te"])
    }
}
