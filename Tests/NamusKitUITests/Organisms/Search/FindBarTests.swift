import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FindBarTests {
    typealias Look = FindBarLook
    typealias Position = FindBarLook.Position

    static let english = Locale(identifier: "en_US")

    static func bar(text: String = "station", current: Int = 1, total: Int? = 12) -> some View {
        FindBar(text: .constant(text), current: current, total: total) {} onNext: {}
            .frame(width: 360)
    }

    @Test("Up goes back while there is a match before, down goes on while there is one after; with none, neither")
    func steps() {
        let first = Position(current: 0, total: 12, hasWords: true)
        #expect(first.hasPrevious == false)
        #expect(first.hasNext)
        let between = Position(current: 5, total: 12, hasWords: true)
        #expect(between.hasPrevious && between.hasNext)
        let last = Position(current: 11, total: 12, hasWords: true)
        #expect(last.hasPrevious)
        #expect(last.hasNext == false)
        let none = Position(current: 0, total: 0, hasWords: true)
        #expect([none.hasPrevious, none.hasNext] == [false, false])
        #expect(Position(current: 20, total: 3, hasWords: true).current == 2, "kept within the matches")
        #expect(Position(current: -1, total: 3, hasWords: true).current == 0)
        #expect(Position(current: 4, total: -2, hasWords: true) == none, "a total below 0 reads as none")
        let searching = Position(current: 4, total: nil, hasWords: true)
        #expect([searching.hasPrevious, searching.hasNext] == [false, false], "while the app searches, neither")
        #expect(searching.current == 0)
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
        let searching = Position(current: 0, total: nil, hasWords: true)
        #expect(Look.shownWords(searching) == nil, "while the app searches, it shows nothing")
        #expect(Look.spokenWords(searching) == nil)
        #expect(AccessibilityWords(Look.positionAccessibility(shown)).label == "Result 2 of 12")
        #expect(String(localized: Look.promptWords) == "Find")
        #expect(String(localized: Look.previousWords) == "Previous Result")
        #expect(String(localized: Look.nextWords) == "Next Result")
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
        let pastLast = Look.next(last, source: .returnKey, events: events) { steps.append("next") }
        #expect(pastLast == false, "there's no match after the last to go to")
        #expect(steps == ["next", "next", "previous"])
        #expect(log.written == [
            Written(.info, "nextTapped source=button"),
            Written(.info, "nextTapped source=return"),
            Written(.info, "previousTapped")
        ])
    }

    @Test("How many matches there are is written at debug in bands, as it appears and as the band changes")
    func bands() {
        let bands = [-3, 0, 1, 2, 9, 10, 400, nil].map { Look.MatchBand($0).description }
        #expect(bands == ["none", "none", "one", "few", "few", "many", "many", "searching"])
        let log = ComponentLog()
        let stage = Stage(Self.bar(total: 12).log(log.log))
        stage.show(Self.bar(current: 2, total: 14).log(log.log))
        stage.show(Self.bar(current: 0, total: 0).log(log.log))
        stage.show(Self.bar(current: 0, total: nil).log(log.log))
        #expect(log.written == [
            Written(.debug, "matches band=many"),
            Written(.debug, "matches band=none"),
            Written(.debug, "matches band=searching")
        ])
        #expect(log.written.contains { $0.message.contains("station") || $0.message.contains("12") } == false)
    }

    @Test("VoiceOver hears where the bar stands, and nothing while the field is empty or the app searches")
    func announcements() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let said = [
            Position(current: 1, total: 12, hasWords: true),
            Position(current: 0, total: 0, hasWords: true),
            Position(current: 0, total: 0, hasWords: false),
            Position(current: 0, total: nil, hasWords: true)
        ].map { Look.announce($0, locale: Self.english, announcer: announcer) }
        #expect(said == [true, true, false, false])
        #expect(heard.words == ["Result 2 of 12", "No results"])
    }

    @Test("A step is the same words and count with another match shown; typing, a new count or a search isn't")
    func stepOrNot() {
        /// The bar with `words` typed, at match `current` of `total`.
        func at(_ words: String, _ current: Int, _ total: Int?) -> Look.Search {
            Look.Search(words: words, position: Position(current: current, total: total, hasWords: !words.isEmpty))
        }
        #expect(Look.isStep(from: at("station", 0, 12), to: at("station", 1, 12)))
        #expect(Look.isStep(from: at("station", 5, 12), to: at("station", 4, 12)))
        #expect(Look.isStep(from: at("station", 0, 12), to: at("station", 0, 12)) == false, "nothing moved")
        #expect(Look.isStep(from: at("statio", 0, 12), to: at("station", 1, 12)) == false, "the words changed")
        #expect(Look.isStep(from: at("station", 0, 12), to: at("station", 1, 14)) == false, "the count changed")
        #expect(Look.isStep(from: at("station", 0, nil), to: at("station", 1, 12)) == false, "the count came in")
    }

    @Test("Return goes to the match after; at the last, or with none, it has where the bar stands said at once")
    func submit() {
        let log = ComponentLog()
        let events = FindBarEvents(log: log.log)
        var stepped = 0
        var said: [Position] = []
        let first = Position(current: 0, total: 3, hasWords: true)
        let last = Position(current: 2, total: 3, hasWords: true)
        let nothing = Position(current: 0, total: 0, hasWords: true)
        for position in [first, last, nothing] {
            Look.submit(position, events: events, onNext: { stepped += 1 }, announce: { said.append($0) })
        }
        #expect(stepped == 1)
        #expect(said == [last, nothing])
        #expect(log.written == [Written(.info, "nextTapped source=return")])
    }

    @Test("Typing rests after a second on the clock it's given; a keystroke first ends the wait")
    func settles() async {
        let clock = ImmediateClock()
        #expect(await Look.settles(stopwatch: Stopwatch(clock)))
        #expect(clock.sleeps == [Look.typingSettles])
        #expect(Look.typingSettles == .seconds(1))
        let wait = Task { await Look.settles(stopwatch: Stopwatch(ManualClock())) }
        wait.cancel()
        #expect(await wait.value == false)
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

    /// On a narrow phone at the largest size the position and its buttons kept to one line, and drew past both sides
    /// of the bar.
    @Test(
        "Where its position and buttons don't fit side by side, the position takes a line of its own above them",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        }
    )
    func positionAboveButtons() throws {
        let bar = FindBar(text: .constant("station"), current: 0, total: 12) {} onNext: {}
        let narrow = ComponentScripts.narrowWidth
        let column = try ComponentScripts.expectInside(bar, textSize: .accessibility5, width: narrow)
        let row = try ScriptDrawing.draw(bar, textSize: .accessibility5, width: 1_200)
        #expect(column.frame.height > row.frame.height, "the position on a line of its own")
    }

    /// Below the accessibility sizes the position and its buttons keep to the field's row, and the field narrows to
    /// leave them room. The field left them about half the row, and where "No results" and the buttons were wider than
    /// that, as in Hindi on a 375-point phone or in English on a narrow one, the bar grew a second row for them.
    @Test(
        "At the default text size its position and buttons stay on the field's row on a phone, in each language",
        arguments: ["en", "hi", "ta", "te"]
    )
    func oneRowAtTheDefaultSize(language: String) throws {
        let locale = try #require(BuiltStrings.languages[language])
        let bar = FindBar(text: .constant("station"), current: 0, total: 0) {} onNext: {}
        let wide = try ScriptDrawing.draw(bar, textSize: .large, locale: locale, width: 1_200)
        for width in [ComponentScripts.narrowWidth, 375] {
            let phone = try ScriptDrawing.draw(bar, textSize: .large, locale: locale, width: width)
            #expect(phone.frame.height == wide.frame.height, "one row at \(width) points, as where everything fits")
        }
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
