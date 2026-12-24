import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SearchSuggestionRowTests {
    @Test("Each kind has its symbol, a clock, a magnifying glass or a grid, unless the tokens give another")
    func symbols() {
        let standard = SearchSuggestionRowTokens()
        #expect(SearchSuggestionRowLook.symbol(of: .recent, tokens: standard) == "clock.arrow.circlepath")
        #expect(SearchSuggestionRowLook.symbol(of: .suggestion, tokens: standard) == "magnifyingglass")
        #expect(SearchSuggestionRowLook.symbol(of: .category, tokens: standard) == "square.grid.2x2")
        #expect(SearchSuggestionRowLook.symbol(of: .recent, tokens: .init(recentSymbol: "clock")) == "clock")
    }

    @Test("VoiceOver reads the words then the kind; Voice Control answers to the words", arguments: [
        (SearchSuggestionRow.Kind.recent, "Recent search"),
        (.suggestion, "Suggestion"),
        (.category, "Category")
    ])
    func spokenWords(kind: SearchSuggestionRow.Kind, words: String) {
        let accessibility = SearchSuggestionRowLook.accessibility(text: "Red shoes", kind: kind)
        #expect(accessibility.spokenGivenLabel == "Red shoes")
        #expect(accessibility.englishValue == words)
        #expect(accessibility.inputLabels.map(\.spokenEnglish) == ["Red shoes"])
    }

    @Test("The fill button is named with the suggestion's words, and answers to \"Fill In\" too")
    func fillNames() {
        #expect(SearchSuggestionRowLook.fillName("Red shoes").spokenWords == "Fill In Red shoes")
        #expect(SearchSuggestionRowLook.otherFillName.spokenWords == "Fill In")
        #expect(SearchSuggestionRowLook.deleteName.spokenWords == "Delete")
    }

    @Test("Choosing, filling and deleting write the row's kind and place at info, and whether a swipe deleted it")
    func logs() {
        let log = ComponentLog()
        let events = SearchSuggestionRowEvents(log: log.log)
        var ran: [String] = []
        SearchSuggestionRowLook.choose(kind: .category, index: 0, events: events) { ran.append("choose") }
        SearchSuggestionRowLook.fill(index: 1, events: events) { ran.append("fill") }
        SearchSuggestionRowLook.delete(index: 2, source: .gesture, events: events) { ran.append("swipe") }
        SearchSuggestionRowLook.delete(index: 3, source: .accessibilityAction, events: events) { ran.append("action") }
        #expect(ran == ["choose", "fill", "swipe", "action"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen kind=category index=0"),
            LogCoverageTests.Written(.info, "filled index=1"),
            LogCoverageTests.Written(.info, "recentDeleted index=2 source=gesture"),
            LogCoverageTests.Written(.info, "recentDeleted index=3 source=accessibilityAction")
        ])
    }

    @Test(
        "The row draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let row = SearchSuggestionRow(
            String("Red shoes"),
            highlights: [0..<3],
            kind: .recent,
            index: 0,
            onFill: {},
            onChoose: {}
        )
        try ComponentDirection.expectDraws(row, width: 280, height: 64, family: family, direction: direction)
    }

    @Test("Words in Hindi, Tamil and Telugu stay inside the row at the largest text size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            SearchSuggestionRow(sample.title, highlights: [0..<2], index: 0, onFill: {}, onChoose: {}),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
