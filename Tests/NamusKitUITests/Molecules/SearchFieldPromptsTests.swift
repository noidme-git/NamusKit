import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A search field whose prompts take turns while it's empty, such as "Search for milk", then "Search for bread":
/// each in turn, a slow cross-fade apart, from the first as the field appears; still on the first while focused,
/// under Reduce Motion and while VoiceOver runs, which reads only the first.
@MainActor
struct SearchFieldPromptsTests {
    /// A moment the turns are counted from.
    static let start = Date(timeIntervalSinceReferenceDate: 820_000_000)

    /// Three prompts, four seconds apart.
    static var rotation: SearchFieldRotation {
        SearchFieldRotation(
            prompts: [Text(verbatim: "Search for milk"), Text(verbatim: "Search for bread"), Text(verbatim: "Eggs")],
            interval: .seconds(4)
        )!
    }

    @Test("Each prompt has its turn for the interval, from the first as the field appears, and back to the first")
    func turns() throws {
        let rotation = Self.rotation
        let seconds: [TimeInterval: Int] = [0: 0, 3.9: 0, 4: 1, 7.9: 1, 8: 2, 12: 0, 16.5: 1, 4_000: 1]
        for (after, index) in seconds {
            #expect(rotation.index(at: Self.start.addingTimeInterval(after), since: Self.start) == index, "\(after)s")
        }
        #expect(rotation.index(at: Self.start.addingTimeInterval(-30), since: Self.start) == 0, "before it appeared")
    }

    @Test("A turn a timeline lands on a hair early, as adding seconds to a date can, is still that turn")
    func landsEarly() {
        let rotation = Self.rotation
        #expect(rotation.index(at: Self.start.addingTimeInterval(4 - 0.000_000_2), since: Self.start) == 1)
        #expect(rotation.index(at: Self.start.addingTimeInterval(3.99), since: Self.start) == 0, "not a turn early")
    }

    @Test("While focused, under Reduce Motion or while VoiceOver runs, the prompts stay on the first")
    func still() {
        #expect(!SearchFieldRotation.isStill(isFocused: false, motion: .standard, isVoiceOverRunning: false))
        #expect(SearchFieldRotation.isStill(isFocused: true, motion: .standard, isVoiceOverRunning: false))
        #expect(SearchFieldRotation.isStill(isFocused: false, motion: .reduced, isVoiceOverRunning: false))
        #expect(SearchFieldRotation.isStill(isFocused: false, motion: .expressive, isVoiceOverRunning: true))
    }

    @Test("The prompt shown is the one whose turn it is, or the first while the prompts stay still")
    func shown() {
        let rotation = Self.rotation
        let later = Self.start.addingTimeInterval(9)
        #expect(rotation.shownIndex(at: later, since: Self.start, isStill: false) == 2)
        #expect(rotation.shownIndex(at: later, since: Self.start, isStill: true) == 0)
    }

    @Test("One prompt doesn't take turns: the field shows it as a plain field does; none reads \"Search\"")
    func onePrompt() {
        #expect(SearchFieldRotation(prompts: [Text(verbatim: "Search for milk")], interval: .seconds(4)) == nil)
        #expect(SearchFieldRotation(prompts: [], interval: .seconds(4)) == nil)
        #expect(SearchFieldLook.spokenPrompt([]) == Text(KitWords.search))
        let eggs = Text(verbatim: "Eggs")
        #expect(SearchFieldLook.spokenPrompt([eggs, Text(verbatim: "Milk")]) == eggs)
    }

    @Test("VoiceOver reads the first prompt only: the text field shows none of its own while the prompts take turns")
    func readsTheFirst() {
        let first = Text(verbatim: "Search for milk")
        #expect(SearchFieldLook.fieldPrompt(first, rotation: Self.rotation) == Text(verbatim: ""))
        #expect(SearchFieldLook.fieldPrompt(first, rotation: nil) == first)
    }

    @Test("An interval under a second is a second, so the prompts never flicker")
    func shortestInterval() throws {
        let prompts = [Text(verbatim: "Milk"), Text(verbatim: "Bread")]
        let rotation = try #require(SearchFieldRotation(prompts: prompts, interval: .milliseconds(10)))
        #expect(rotation.interval == .seconds(1))
        #expect(rotation.index(at: Self.start.addingTimeInterval(1), since: Self.start) == 1)
    }

    @Test("Drawn under Reduce Motion, the empty field shows the first prompt and not the next; typed, it shows neither")
    func drawnStill() throws {
        func field(text: String) -> some View {
            SearchField(
                text: .constant(text),
                prompts: [
                    ComponentDirection.probe(ComponentDirection.red),
                    ComponentDirection.probe(ComponentDirection.blue)
                ]
            )
            .frame(width: 300)
            .environment(\._accessibilityReduceMotion, true)
        }
        let empty = try ComponentDirection.draw(field(text: ""), in: .solid, direction: .leftToRight)
        #expect(empty.centreColumn(of: ComponentDirection.red) != nil, "the first prompt shows")
        #expect(empty.centreColumn(of: ComponentDirection.blue) == nil, "the next waits its turn")
        let typed = try ComponentDirection.draw(field(text: "Red shoes"), in: .solid, direction: .leftToRight)
        #expect(typed.centreColumn(of: ComponentDirection.red) == nil, "the words take the prompt's place")
    }

    /// The turns were four seconds long and started five seconds before the drawing, so a stall of three seconds
    /// between building the field and drawing it, as a loaded machine can give, drew the first prompt's next turn.
    @Test("Drawn at the second prompt's turn, only it shows: the text field draws no prompt of its own under it")
    func drawnTurn() throws {
        let prompts = [ComponentDirection.red, ComponentDirection.blue].map { ComponentDirection.probe($0) }
        // Ten-minute turns, started fifteen minutes ago: the second's turn lasts five minutes past the drawing.
        var field = SearchField(text: .constant(""), prompts: prompts, interval: .seconds(600))
        field.rotation?.start = Date.now.addingTimeInterval(-900)
        let drawn = try ComponentDirection.draw(field.frame(width: 300), in: .solid, direction: .leftToRight)
        #expect(drawn.centreColumn(of: ComponentDirection.blue) != nil, "the second prompt's turn, half through it")
        #expect(drawn.centreColumn(of: ComponentDirection.red) == nil, "the first waits, and the field shows no name")
    }

    @Test("The prompt sits at the leading edge, in both directions", arguments: ComponentDirection.directions)
    func mirrors(direction: LayoutDirection) throws {
        let field = SearchField(
            text: .constant(""),
            prompts: [ComponentDirection.probe(ComponentDirection.red), Text(verbatim: "Bread")]
        )
        .frame(width: 300)
        .environment(\._accessibilityReduceMotion, true)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: field,
            family: .solid,
            direction: direction
        )
    }

    @Test("A field whose prompts take turns draws inside its frame in every theme and both directions",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let prompts = [Text(verbatim: "Search for milk"), Text(verbatim: "Eggs")]
        let field = SearchField(text: .constant(""), prompts: prompts)
        try ComponentDirection.expectDraws(field, width: 300, height: 60, family: family, direction: direction)
    }
}
