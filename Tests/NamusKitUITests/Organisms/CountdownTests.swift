import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CountdownTests {
    /// The moment the countdowns are drawn at.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("VoiceOver hears \"Ending soon\" as it starts warning and \"Ended\" as it ends, and nothing while it runs")
    func announcements() {
        #expect(CountdownLook.announcement(for: .running) == nil)
        #expect(CountdownLook.announcement(for: .endingSoon).flatMap { ViewAccessibility.Words.kit($0).english }
            == "Ending soon")
        #expect(CountdownLook.announcement(for: .ended).flatMap { ViewAccessibility.Words.kit($0).english } == "Ended")
    }

    @Test("The symbol takes the warning's colour once little is left, and the colour for marks otherwise")
    func symbolColour() {
        #expect(CountdownLook.iconColoring(.running) == .neutral)
        #expect(CountdownLook.iconColoring(.endingSoon) == .warning)
        #expect(CountdownLook.iconColoring(.ended) == .neutral)
        #expect(CountdownTokens().resolvedSystemImage == "timer")
    }

    @Test("A countdown that starts warning and ends while it shows announces each once; appearing announces nothing")
    func announcesPhaseChanges() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let heard = HeardAnnouncements()
        func line(secondsLeft: TimeInterval) -> some View {
            CountdownLine(
                now: Self.now,
                end: Self.now.addingTimeInterval(secondsLeft),
                warning: 3_600,
                endedText: Text(verbatim: Written.appText)
            )
            .environment(\.announcer, Announcer { heard.announce($0) })
            .environment(\.locale, Locale(identifier: "en"))
            .log(log)
        }
        let stage = Stage(line(secondsLeft: 3 * 60 * 60))
        stage.show(line(secondsLeft: 30 * 60))
        stage.show(line(secondsLeft: -60))
        let announced = sink.entries.filter { $0.message.hasPrefix("announced") }
        #expect(announced.map(\.message) == ["announced phase=endingSoon", "announced phase=ended"])
        #expect(heard.words == ["Ending soon", "Ended"], "announced through the environment's announcer")
        #expect(announced.allSatisfy { $0.level == .debug && $0.category == CountdownEvents.category })
        #expect(sink.entries.contains { $0.message == "appeared phase=running" })
        #expect(!sink.entries.contains { $0.message.contains(Written.appText) })
    }

    @Test("It reads as its time does, \"Time left\" and the time in words, and its symbol says nothing")
    func words() {
        let line = CountdownLine(
            now: Self.now,
            end: Self.now.addingTimeInterval(2 * 60 * 60 + 14 * 60),
            warning: 3_600,
            endedText: Text(verbatim: "Deal ended")
        )
        let applied = AppliedAccessibilityReading.values(in: line)
        let time = applied.first { !$0.isHidden && $0.label != .own }
        #expect(time?.englishLabel == "Time left")
        #expect(time?.englishValue == "2 hours, 14 minutes")
        #expect(applied.contains(Icon(systemImage: "timer").accessibility))
    }

    /// Right to left rested on a check that the countdown drew; this one finds where its symbol goes.
    @Test(
        "The symbol leads the words: on the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func symbolLeads(family: Theme.Family) throws {
        // Ended, so the app's words, a probe, show after the symbol.
        let line = CountdownLine(
            now: Self.now,
            end: Self.now.addingTimeInterval(-60),
            warning: 3_600,
            endedText: ComponentDirection.probe(ComponentDirection.red)
        )
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: false,
                in: line,
                family: family,
                direction: direction
            )
        }
    }
}
