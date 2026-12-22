import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SuggestionChipsTests {
    static let replies = ["Is this still available?", "Can you do less?", "Where can we meet?"]

    @Test("VoiceOver reads a group, \"Suggestions\", with a button for each named by its words, as Voice Control is")
    func spokenWords() {
        #expect(SuggestionChipsLook.accessibility.element == .container)
        #expect(SuggestionChipsLook.accessibility.englishLabel == "Suggestions")
        let chip = SuggestionChipsLook.chipAccessibility(Text(verbatim: "Where can we meet?"))
        #expect(chip.spokenGivenLabel == "Where can we meet?")
        #expect(chip.inputLabels.map(\.spokenEnglish) == ["Where can we meet?"])
    }

    @Test("As drawn, each suggestion is a kit button, taking the keyboard's focus ring, inside the named group")
    func drawn() {
        let applied = AppliedAccessibilityReading.values(in: SuggestionChips(Self.replies) { _ in })
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == Self.replies.count)
        #expect(applied.contains(SuggestionChipsLook.accessibility))
        let words = applied.map(AccessibilityWords.init)
        for reply in Self.replies {
            #expect(words.contains(AccessibilityWords(SuggestionChipsLook.chipAccessibility(Text(verbatim: reply)))))
        }
    }

    @Test("With no suggestions the row draws nothing and says nothing")
    func empty() {
        #expect(AppliedAccessibilityReading.values(in: SuggestionChips([String]()) { _ in }).isEmpty)
    }

    @Test("Choosing tells the app the place, which the log writes, never the words; how many show is written at debug")
    func logs() {
        let log = ComponentLog()
        var chosen: [Int] = []
        SuggestionChipsLook.choose(2, events: SuggestionChipsEvents(log: log.log)) { chosen.append($0) }
        func chips(_ count: Int) -> some View {
            SuggestionChips(Array(Self.replies.prefix(count))) { _ in }.log(log.log)
        }
        let stage = Stage(chips(2))
        stage.show(chips(3))
        #expect(chosen == [2])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen index=2"),
            LogCoverageTests.Written(.debug, "shown count=2"),
            LogCoverageTests.Written(.debug, "shown count=3")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("available") })
    }

    /// Smart replies change after each message, as many each time: the row wrote only the first ones it showed.
    @Test("New suggestions are written as they change, even as many as before; the same ones again write nothing")
    func newSuggestionsWritten() {
        let log = ComponentLog()
        func chips(_ replies: [String]) -> some View {
            SuggestionChips(replies) { _ in }.log(log.log)
        }
        let next = ["Sounds good", "Not today", "Call me later"]
        let stage = Stage(chips(Self.replies))
        stage.show(chips(next))
        stage.show(chips(next))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "shown count=3"),
            LogCoverageTests.Written(.debug, "shown count=3")
        ])
    }

    @Test(
        "The first suggestion sits at the leading edge, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingFirst(family: Theme.Family, direction: LayoutDirection) throws {
        let chips = SuggestionChips([
            ComponentDirection.probe(ComponentDirection.red),
            ComponentDirection.probe(ComponentDirection.blue)
        ]) { _ in }
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: chips.frame(width: 240),
            family: family,
            direction: direction
        )
    }

    @Test("Suggestions in each script scroll inside a narrow phone at the largest size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            SuggestionChips([sample.title, sample.label]) { _ in },
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
