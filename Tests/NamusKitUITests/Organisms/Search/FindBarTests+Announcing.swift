import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// What a find bar announces as people type and step, and which of its buttons act, drawn as an app shows it.
extension FindBarTests {
    /// The bar with `text` in its field, showing match `current` of `total`, its waits on `clock` and its
    /// announcements heard by `heard`, in English.
    static func bar(
        _ text: String,
        current: Int = 0,
        total: Int?,
        clock: ManualClock,
        heard: HeardAnnouncements
    ) -> some View {
        FindBar(text: .constant(text), current: current, total: total) {} onNext: {}
            .frame(width: 360)
            .environment(\.viewClock, ViewClock(clock))
            .environment(\.announcer, Announcer { heard.announce($0) })
            .environment(\.locale, english)
    }

    /// Each keystroke changed the count, and each change was announced: "Result 1 of 120", "Result 1 of 40", and on,
    /// over the words being typed.
    @Test("Typing is heard once it settles on the view's clock, as the count it settled on; a step is heard at once")
    func typingSettles() async throws {
        let clock = ManualClock()
        let heard = HeardAnnouncements()
        let stage = Stage(Self.bar("", total: 0, clock: clock, heard: heard))
        for (text, total) in [("s", 120), ("st", 40), ("sta", 12), ("stat", 5), ("stati", 3)] {
            stage.show(Self.bar(text, total: total, clock: clock, heard: heard))
            await settle()
        }
        try #require(heard.words.isEmpty, "nothing is heard while the person types: \(heard.words)")
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .milliseconds(999))
        await settle()
        #expect(heard.words.isEmpty, "not before typing has settled for a second")
        clock.advance(by: .milliseconds(1))
        await settle()
        #expect(heard.words == ["Result 1 of 3"])

        stage.show(Self.bar("stati", current: 1, total: 3, clock: clock, heard: heard))
        await settle()
        #expect(heard.words == ["Result 1 of 3", "Result 2 of 3"], "a step is heard at once")
        #expect(clock.sleeperCount == 0, "a step waits for nothing")
    }

    @Test("A keystroke while it waits starts the wait again; an empty field, or a search not yet counted, says nothing")
    func typingWaitsAgain() async throws {
        let clock = ManualClock()
        let heard = HeardAnnouncements()
        let stage = Stage(Self.bar("stati", current: 1, total: 3, clock: clock, heard: heard))
        stage.show(Self.bar("statio", total: 2, clock: clock, heard: heard))
        await settle()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .milliseconds(600))
        await settle()
        stage.show(Self.bar("station", total: 0, clock: clock, heard: heard))
        await settle()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .milliseconds(600))
        await settle()
        #expect(heard.words.isEmpty, "a keystroke while it waits starts the wait again: \(heard.words)")
        clock.advance(by: .milliseconds(400))
        await settle()
        #expect(heard.words == ["No results"])

        for text in ["", "platform"] {
            stage.show(Self.bar(text, total: text.isEmpty ? 0 : nil, clock: clock, heard: heard))
            await settle()
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(1))
            await settle()
        }
        #expect(heard.words == ["No results"], "an empty field, and words the app is still searching, say nothing")
        stage.show(Self.bar("platform", current: 0, total: 4, clock: clock, heard: heard))
        await settle()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await settle()
        #expect(heard.words == ["No results", "Result 1 of 4"], "the count, once the app has it, as typing rests")
    }

    /// Where the bar stands, and the buttons that act there.
    struct End: Sendable, CustomTestStringConvertible {
        let current: Int
        let total: Int?
        let acting: [String]

        var testDescription: String {
            "match \(current) of \(total.map(String.init) ?? "a count not yet in")"
        }
    }

    /// Activated as VoiceOver, Voice Control and Full Keyboard Access do, a button that's off does nothing and writes
    /// no tap: the bar turns it off, not only its step.
    @Test("At the first match the up button is off, at the last the down one, with none or searching both", arguments: [
        End(current: 0, total: 12, acting: ["next"]),
        End(current: 5, total: 12, acting: ["previous", "next"]),
        End(current: 11, total: 12, acting: ["previous"]),
        End(current: 0, total: 0, acting: []),
        End(current: 3, total: nil, acting: [])
    ])
    func buttonsOff(at end: End) throws {
        let log = ComponentLog()
        var steps: [String] = []
        let drawn = DrawnAccessibility(
            FindBar(text: .constant("station"), current: end.current, total: end.total) {
                steps.append("previous")
            } onNext: {
                steps.append("next")
            }
            .frame(width: 360)
            .log(log.log)
        )
        try drawn.activate(named: "Previous Result")
        try drawn.activate(named: "Next Result")
        #expect(steps == end.acting)
        let taps = log.sink.entries.filter { $0.category == IconButtonEvents.category }
        #expect(taps.count == end.acting.count, "a button that's off writes no tap")
    }

    @Test(
        "Where it stands, \"2 of 12\", is drawn in the script's own digits, inside a narrow phone at the largest size",
        arguments: ScriptSample.all
    )
    func positionDigits(sample: ScriptSample) throws {
        try ComponentScripts.expectNativeDigits(
            FindBar(text: .constant(sample.label), current: 1, total: 12) {} onNext: {},
            sample: sample,
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}
