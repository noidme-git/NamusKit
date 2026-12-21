import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FindBarTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = FindBarLook
    typealias Position = FindBarLook.Position

    static let english = Locale(identifier: "en_US")

    static func bar(text: String = "station", current: Int = 1, total: Int = 12) -> some View {
        FindBar(text: .constant(text), current: current, total: total) {} onNext: {}
            .frame(width: 360)
    }

    @Test("Up goes back while there is a match before, down goes on while there is one after; with none, neither")
    func steps() {
        let first = Position(current: 0, total: 12, hasWords: true)
        #expect(!first.hasPrevious)
        #expect(first.hasNext)
        let between = Position(current: 5, total: 12, hasWords: true)
        #expect(between.hasPrevious && between.hasNext)
        let last = Position(current: 11, total: 12, hasWords: true)
        #expect(last.hasPrevious)
        #expect(!last.hasNext)
        let none = Position(current: 0, total: 0, hasWords: true)
        #expect(!none.hasPrevious && !none.hasNext)
        #expect(Position(current: 20, total: 3, hasWords: true).current == 2, "kept within the matches")
        #expect(Position(current: -1, total: 3, hasWords: true).current == 0)
        #expect(Position(current: 4, total: -2, hasWords: true) == none, "a total below 0 reads as none")
    }

    @Test("It shows 2 of 12, or No results, and nothing while the field is empty; VoiceOver hears Result 2 of 12")
    func words() {
        let shown = Position(current: 1, total: 12, hasWords: true)
        let nothing = Position(current: 0, total: 0, hasWords: true)
        let empty = Position(current: 0, total: 0, hasWords: false)
        #expect(Look.shownWords(shown).map { String(localized: $0) } == "2 of 12")
        #expect(Look.shownWords(nothing).map { String(localized: $0) } == "No results")
        #expect(Look.shownWords(empty) == nil)
        #expect(Look.spokenWords(shown).map { String(localized: $0) } == "Result 2 of 12")
        #expect(Look.spokenWords(nothing).map { String(localized: $0) } == "No results")
        #expect(Look.spokenWords(empty) == nil)
        #expect(AccessibilityWords(Look.positionAccessibility(shown)).label == "Result 2 of 12")
        #expect(String(localized: Look.promptWords) == "Find")
        #expect(String(localized: Look.previousWords) == "Previous result")
        #expect(String(localized: Look.nextWords) == "Next result")
    }

    @Test("A step runs the app's action and is written at info, with how it was asked for; past either end, nothing")
    func stepping() {
        let log = ComponentLog()
        let events = FindBarEvents(log: log.log)
        var steps: [String] = []
        let first = Position(current: 0, total: 3, hasWords: true)
        let last = Position(current: 2, total: 3, hasWords: true)
        Look.next(first, source: .button, events: events) { steps.append("next") }
        Look.next(first, source: .returnKey, events: events) { steps.append("next") }
        Look.previous(last, events: events) { steps.append("previous") }
        Look.previous(first, events: events) { steps.append("previous") }
        Look.next(last, source: .returnKey, events: events) { steps.append("next") }
        #expect(steps == ["next", "next", "previous"])
        #expect(log.written == [
            Written(.info, "nextTapped source=button"),
            Written(.info, "nextTapped source=return"),
            Written(.info, "previousTapped")
        ])
    }

    @Test("How many matches there are is written at debug in bands, as it appears and as the band changes")
    func bands() {
        let bands = [-3, 0, 1, 2, 9, 10, 400].map(Look.MatchBand.init)
        #expect(bands == [.none, .none, .one, .few, .few, .many, .many])
        let log = ComponentLog()
        let stage = Stage(Self.bar(total: 12).log(log.log))
        stage.show(Self.bar(current: 2, total: 14).log(log.log))
        stage.show(Self.bar(current: 0, total: 0).log(log.log))
        #expect(log.written == [Written(.debug, "matches band=many"), Written(.debug, "matches band=none")])
        #expect(!log.written.contains { $0.message.contains("station") || $0.message.contains("12") })
    }

    @Test("As the position changes, VoiceOver hears where the bar stands, and nothing once the field is empty")
    func announcements() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let empty = Position(current: 0, total: 0, hasWords: false)
        let found = Position(current: 0, total: 12, hasWords: true)
        let stepped = Position(current: 1, total: 12, hasWords: true)
        let nothing = Position(current: 0, total: 0, hasWords: true)
        for (old, new) in [(empty, found), (found, stepped), (stepped, stepped), (stepped, nothing), (nothing, empty)] {
            Look.announce(from: old, to: new, locale: Self.english, announcer: announcer)
        }
        #expect(heard.words == ["Result 1 of 12", "Result 2 of 12", "No results"])
    }

    @Test("VoiceOver reads where the bar stands as one element, in words")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.bar())
        #expect(applied.contains(Look.positionAccessibility(Position(current: 1, total: 12, hasWords: true))))
        let empty = AppliedAccessibilityReading.values(in: Self.bar(text: "", current: 0, total: 0))
        #expect(!empty.contains(Look.positionAccessibility(Position(current: 0, total: 0, hasWords: true))))
    }

    @Test(
        "The bar draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        // Room round the bar for the shadow the elevated family gives its surface.
        try ComponentDirection.expectDraws(
            Self.bar().padding(20),
            width: 400,
            height: 200,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its field, position and buttons stay inside it on a narrow phone, up to the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        for (text, total) in [("station", 12), ("platform", 0)] {
            try ComponentScripts.expectInside(
                FindBar(text: .constant(text), current: 0, total: total) {} onNext: {},
                textSize: textSize,
                width: ComponentScripts.narrowWidth,
                text
            )
        }
    }
}
