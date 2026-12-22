import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A search suggestion with the app's words for where it searches, such as "in Audio": what VoiceOver reads, where
/// the words are drawn, either way round, and what the row writes.
@MainActor
struct SearchSuggestionRowScopeTests {
    static let text = "Wireless earbuds"
    static let scope = Text(verbatim: "in Audio")

    /// A suggestion row with the scope `scope`, doing nothing when chosen.
    static func row(scope: Text? = Self.scope, kind: SearchSuggestionRow.Kind = .suggestion) -> SearchSuggestionRow {
        SearchSuggestionRow(text, kind: kind, scope: scope, index: 0) {}
    }

    @Test("VoiceOver reads the words, then the scope, then the kind: \"Wireless earbuds, in Audio, Suggestion\"")
    func spoken() {
        let reading = SearchSuggestionRowLook.accessibility(text: Self.text, kind: .suggestion, scope: Self.scope)
        #expect(reading.spokenGivenLabel == "Wireless earbuds, in Audio")
        #expect(reading.englishValue == "Suggestion")
        // Voice Control answers to the suggestion's words, which are what people see first and say.
        #expect(reading.inputLabels.map(\.spokenEnglish) == ["Wireless earbuds"])
        #expect(AppliedAccessibilityReading.values(in: Self.row()).contains(reading))
    }

    @Test("Without a scope the row reads as it always has")
    func withoutScope() {
        let reading = SearchSuggestionRowLook.accessibility(text: Self.text, kind: .recent)
        #expect(reading.spokenGivenLabel == "Wireless earbuds")
        #expect(reading.englishValue == "Recent search")
        #expect(AppliedAccessibilityReading.values(in: Self.row(scope: nil, kind: .recent)).contains(reading))
    }

    @Test(
        "The scope sits under the words, at their leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func scopeUnderTheWords(family: Theme.Family, direction: LayoutDirection) throws {
        // Words across the row, so a scope at the words' leading edge lies well before the middle of what's drawn.
        // All of them matched, so they're drawn in the main text colour, apart from the scope's quieter one.
        let words = "Wireless earbuds with a charging case, noise cancelling, in midnight blue"
        let row = SearchSuggestionRow(
            words,
            highlights: [0..<words.count],
            scope: ComponentDirection.probe(ComponentDirection.red),
            index: 0
        ) {}
        .frame(width: 300)
        let pixels = try ComponentDirection.draw(row, in: family, direction: direction)
        let ink = family.theme.palette(for: .light).primaryText
        let scope = try #require(pixels.rows(showing: ComponentDirection.red).min(), "\(family), \(direction)")
        let wordsEnd = try #require(pixels.rows(showing: ink).max(), "\(family), \(direction)")
        #expect(scope > wordsEnd, "\(family), \(direction): the scope starts at \(scope), the words end at \(wordsEnd)")
        try ComponentDirection.expect(ComponentDirection.red, isLeading: true, in: row, family: family,
                                      direction: direction)
    }

    @Test("The scope is drawn in the theme's quieter text, and a row with one is taller than one without")
    func drawn() throws {
        #expect(SearchSuggestionRowLook.scopeLook.coloring == .secondary)
        let palette = Theme.Family.glass.theme.palette(for: .light)
        // The words all matched, so they're in the main text colour, and the quieter colour is the scope's.
        func drawn(scope: Text?) throws -> Pixels {
            let row = SearchSuggestionRow(Self.text, highlights: [0..<Self.text.count], scope: scope, index: 0) {}
            return try ComponentDirection.draw(row.frame(width: 300), in: .glass, direction: .leftToRight)
        }
        let scoped = try drawn(scope: Self.scope)
        let plain = try drawn(scope: nil)
        let quiet = { (pixels: Pixels) in pixels.count(of: palette.secondaryText, inColumns: 0..<pixels.width) }
        #expect(quiet(scoped) > quiet(plain))
        #expect(scoped.height > plain.height)
    }

    @Test("Choosing it writes its kind and place, never its words or its scope")
    func logs() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        _ = Stage(SearchSuggestionRow(appText, scope: Text(verbatim: appText), index: 3) {}.log(log.log))
        #expect(log.sink.entries.isEmpty)
        SearchSuggestionRowLook.choose(
            kind: .category,
            index: 3,
            events: SearchSuggestionRowEvents(log: log.log),
            onChoose: {}
        )
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen kind=category index=3")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    @Test(
        "Its scope in Hindi, Tamil and Telugu shows whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            SearchSuggestionRow(String("Kq"), scope: title, index: 0) {}
        }
    }
}
