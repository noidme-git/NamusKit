import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The outcome template: a symbol for each status that differs by its shape and its name as well as its colour, the
/// refresh while pending on the view clock, what it writes, its actions, and its layout in both directions and at the
/// largest text size.
@MainActor
struct OutcomeTemplateTests {
    @Test("Each status has a symbol of its own shape and tone: a check for success, a cross for failure, a clock")
    func symbols() {
        typealias Symbol = OutcomeTemplateLook.Symbol
        #expect(OutcomeTemplateLook.symbol(for: .success) == Symbol(glyph: "checkmark", tone: .success))
        #expect(OutcomeTemplateLook.symbol(for: .failure) == Symbol(glyph: "xmark", tone: .danger))
        #expect(OutcomeTemplateLook.symbol(for: .pending) == Symbol(glyph: "clock", tone: .warning))
    }

    @Test("Each status's symbol is named in the kit's words, keyed to the template, so VoiceOver hears it")
    func symbolWords() {
        #expect(OutcomeTemplateLook.statusWords(.success).key == "outcome-template.success")
        #expect(OutcomeTemplateLook.statusWords(.failure).key == "outcome-template.failure")
        #expect(OutcomeTemplateLook.statusWords(.pending).key == "outcome-template.pending")
    }

    @Test("Only a pending outcome refreshes, and only where the app gave a refresh")
    func refreshesWhilePending() {
        #expect(OutcomeTemplateLook.refreshes(.pending, hasRefresh: true))
        #expect(!OutcomeTemplateLook.refreshes(.pending, hasRefresh: false))
        #expect(!OutcomeTemplateLook.refreshes(.success, hasRefresh: true))
        #expect(!OutcomeTemplateLook.refreshes(.failure, hasRefresh: true))
    }

    @Test("A refresh waits its interval on the clock it's given, then runs the app's refresh once")
    func refreshWaits() async {
        let clock = ImmediateClock()
        let counter = RefreshCounter()
        let refreshed = await OutcomeTemplateLook.refresh(after: .seconds(4), stopwatch: Stopwatch(clock)) {
            counter.runs += 1
        }
        #expect(refreshed)
        #expect(clock.sleeps == [.seconds(4)])
        #expect(counter.runs == 1)
    }

    @Test("A refresh whose wait is cancelled, as when the outcome settles or the screen goes, runs nothing")
    func refreshCancelled() async {
        let counter = RefreshCounter()
        let wait = Task { @MainActor in
            await OutcomeTemplateLook.refresh(after: .seconds(4), stopwatch: Stopwatch(ManualClock())) {
                counter.runs += 1
            }
        }
        wait.cancel()
        #expect(await wait.value == false)
        #expect(counter.runs == 0)
    }

    @Test("The events write the status at notice and each refresh at debug, with the status after it")
    func entries() {
        let log = ComponentLog()
        let events = OutcomeTemplateEvents(log: log.log)
        events.outcome(.pending)
        events.refreshed(.success)
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "outcome status=pending"),
            LogCoverageTests.Written(.debug, "refreshed status=success")
        ])
        #expect(log.sink.entries.map(\.category) == Array(repeating: OutcomeTemplateEvents.category, count: 2))
    }

    @Test("The app's bar is drawn with the outcome, pinned at the bottom, where it writes its own taps")
    func barIsDrawn() {
        let applied = AppliedAccessibilityReading.values(
            in: OutcomeTemplate(
                String("Order placed"),
                status: .success,
                bar: { ActionBar(primary: BarAction(String("Done")) {}) }
            )
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(ActionBarLook.accessibility))
    }

    @Test("Drawn under a log, it writes the status as it's first drawn and as it changes, never the app's words")
    func drawnStatus() {
        let log = ComponentLog()
        func outcome(_ status: OutcomeStatus) -> some View {
            OutcomeTemplate(
                LogCoverageTests.appText,
                status: status,
                detail: Text(verbatim: LogCoverageTests.appText)
            ) {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(log.log)
        }
        let stage = Stage(outcome(.pending))
        stage.show(outcome(.success))
        let written = log.sink.entries.filter { $0.category == OutcomeTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "outcome status=pending"),
            LogCoverageTests.Written(.notice, "outcome status=success")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("While pending it reads as pending, never as done: the symbol VoiceOver hears follows the app's status")
    func neverEarly() {
        func spoken(_ status: OutcomeStatus) -> [String] {
            AppliedAccessibilityReading.values(
                in: OutcomeTemplate(String("Payment"), status: status).frame(width: 390, height: 640)
            )
            .compactMap(\.spokenGivenLabel)
        }
        #expect(spoken(.pending).contains("Pending"))
        #expect(!spoken(.pending).contains("Success"))
        #expect(spoken(.success).contains("Success"))
        #expect(spoken(.failure).contains("Failed"))
    }

    @Test("A status that settles is announced in the kit's words, so VoiceOver hears it without moving")
    func announcesStatus() {
        let heard = HeardAnnouncements()
        OutcomeTemplateLook.announce(.success, in: Locale(identifier: "en"), through: Announcer { heard.announce($0) })
        OutcomeTemplateLook.announce(.failure, in: Locale(identifier: "en"), through: Announcer { heard.announce($0) })
        #expect(heard.words == ["Success", "Failed"])
    }

    @Test("Drawn, it announces only a change of status: the first status is read where the screen is")
    func drawnAnnouncements() {
        let heard = HeardAnnouncements()
        func outcome(_ status: OutcomeStatus) -> some View {
            OutcomeTemplate(String("Payment"), status: status)
                .frame(width: 390, height: 640)
                .environment(\.announcer, Announcer { heard.announce($0) })
        }
        let stage = Stage(outcome(.pending))
        stage.show(outcome(.pending))
        stage.show(outcome(.success))
        #expect(heard.words == ["Success"])
    }

    @Test("The title is read as a heading")
    func titleIsAHeading() {
        #expect(OutcomeTemplateLook.title.traits == .isHeader)
        let applied = AppliedAccessibilityReading.values(
            in: OutcomeTemplate(String("Order placed"), status: .success).frame(width: 390, height: 640)
        )
        #expect(applied.contains(OutcomeTemplateLook.title))
    }

    @Test("It takes a title as a key, a resource, a string or a text")
    func titles() {
        let resource = LocalizedStringResource("Order placed")
        _ = OutcomeTemplate("Order placed", status: .success)
        _ = OutcomeTemplate(resource, status: .success)
        _ = OutcomeTemplate(String("Order placed"), status: .success)
        _ = OutcomeTemplate(Text(verbatim: "Order placed"), status: .success)
    }

    @Test(
        "The facts lead: a fact's first part is on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func factsLead(direction: LayoutDirection) throws {
        let outcome = OutcomeTemplate(String("Order placed"), status: .success) {
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: outcome,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its symbol, words and facts scroll inside the screen rather than spill out of it")
    func largestText() throws {
        let outcome = OutcomeTemplate(
            String("Your payment is being checked with your bank"),
            status: .pending,
            detail: Text(verbatim: "We'll update this page when your bank answers. You can leave it; we'll tell you.")
        ) {
            Text(verbatim: "Reference ORD-2026-11-30-1234")
            Text(verbatim: "Paid with a card ending 4242")
            Text(verbatim: "30 November 2026")
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(outcome, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// How many times a test's refresh ran.
@MainActor
private final class RefreshCounter {
    var runs = 0
}
