import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SafetyMenuTests {
    static let reasons = [ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))]
    private typealias Look = SafetyMenuLook
    private typealias Written = LogCoverageTests.Written

    static func menu(block: (@MainActor () async throws -> Void)? = {}) -> SafetyMenu<EmptyView> {
        SafetyMenu(
            name: "Asha",
            reasons: reasons,
            reportQuestion: Text(verbatim: "Why are you reporting Asha?"),
            report: { _, _ in },
            block: block
        )
    }

    @Test("Choosing Report opens the form and choosing Block asks first, each written at info by its name")
    func choosing() {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        #expect(Look.choose(.report, events: events) == .showForm)
        #expect(Look.choose(.block, events: events) == .confirm)
        #expect(log.written == [Written(.info, "chosen action=report"), Written(.info, "chosen action=block")])
    }

    @Test("A report sent is written as completed; one that fails is written by the error's kind and fails the form too")
    func reporting() async throws {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        var sent: [String] = []
        try await Look.submit(reasonID: "fake", details: "", events: events) { reason, _ in sent.append(reason) }
        #expect(sent == ["fake"])
        await #expect(throws: FakeSafetyFailure.self) {
            try await Look.submit(reasonID: "fake", details: "", events: events) { _, _ in
                throw FakeSafetyFailure.offline
            }
        }
        #expect(log.written == [
            Written(.info, "completed action=report"),
            Written(.error, "failed action=report error=FakeSafetyFailure.offline")
        ])
    }

    @Test("Blocking, once confirmed, runs the app's once and says whether it went; a failure is written at error")
    func blocking() async {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        var blocked = 0
        let went = await Look.block(events: events) { blocked += 1 }
        #expect(went)
        #expect(blocked == 1)
        let failed = await Look.block(events: events) { throw FakeSafetyFailure.offline }
        #expect(!failed)
        #expect(log.written == [
            Written(.info, "completed action=block"),
            Written(.error, "failed action=block error=FakeSafetyFailure.offline")
        ])
    }

    /// Two confirmed blocks in a row ran the app's block twice, and the doc said the menu waited on it.
    @Test("While the app blocks, Block takes no taps and a second block is ignored; once it ends, Block works again")
    func oneBlockAtATime() async {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        let state = HeldValue(SafetyMenuState())
        #expect(Look.isEnabled(.block, in: state.value))
        var blocked = 0
        var again = 0
        await Look.block(state: state.binding, events: events) {
            blocked += 1
            #expect(!Look.isEnabled(.block, in: state.value), "Block takes no taps while it runs")
            #expect(Look.isEnabled(.report, in: state.value), "Report still does")
            await Look.block(state: state.binding, events: events) { again += 1 }
        }
        #expect(blocked == 1)
        #expect(again == 0, "a second block while one runs is ignored")
        #expect(Look.isEnabled(.block, in: state.value), "Block works again once it ends")
        #expect(!state.value.hasFailed)
        await Look.block(state: state.binding, events: events) { throw FakeSafetyFailure.offline }
        #expect(state.value.hasFailed, "a failed block is said in the menu's alert")
        #expect(Look.isEnabled(.block, in: state.value), "and can be tried again")
        #expect(log.written == [
            Written(.info, "completed action=block"),
            Written(.error, "failed action=block error=FakeSafetyFailure.offline")
        ])
    }

    /// The sheet closed while a report was on its way: it was written as cancelled, and a failure then went unsaid,
    /// since the form that says it had gone.
    @Test("A report's sheet stays open while it sends; a failure once the sheet has gone goes to the menu's alert")
    func reportSending() async throws {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        let state = HeldValue(SafetyMenuState())
        state.value.openReport()
        #expect(state.value.isReporting)
        #expect(state.value.canCloseReport)
        try await Look.send(reasonID: "fake", details: "", state: state.binding, events: events) { _, _ in
            #expect(!state.value.canCloseReport, "no closing while it sends")
        }
        #expect(state.value.canCloseReport, "closing once it's sent")
        // A failure while the form shows is the form's to say, which keeps what the person chose and wrote.
        await #expect(throws: FakeSafetyFailure.self) {
            try await Look.send(reasonID: "fake", details: "", state: state.binding, events: events) { _, _ in
                throw FakeSafetyFailure.offline
            }
        }
        #expect(!state.value.hasFailed)
        #expect(state.value.canCloseReport, "closing once it failed")
        // The app took the sheet away while the report was on its way, then the report failed.
        await #expect(throws: FakeSafetyFailure.self) {
            try await Look.send(reasonID: "fake", details: "", state: state.binding, events: events) { _, _ in
                state.value.isReporting = false
                throw FakeSafetyFailure.offline
            }
        }
        #expect(state.value.hasFailed, "the menu's alert says it")
        #expect(log.written == [
            Written(.info, "completed action=report"),
            Written(.error, "failed action=report error=FakeSafetyFailure.offline"),
            Written(.error, "failed action=report error=FakeSafetyFailure.offline")
        ])
    }

    @Test("Leaving the report's sheet with nothing sent or sending is written as cancelled; once sent or sending, not")
    func reportDismissed() async throws {
        let log = ComponentLog()
        let events = SafetyMenuEvents(log: log.log)
        let state = HeldValue(SafetyMenuState())
        state.value.openReport()
        Look.reportDismissed(state.value, events: events)
        try await Look.send(reasonID: "fake", details: "", state: state.binding, events: events) { _, _ in
            Look.reportDismissed(state.value, events: events)
        }
        Look.reportDismissed(state.value, events: events)
        state.value.openReport()
        #expect(state.value.report == .notSent, "a form opened again starts over")
        events.confirmed(.block)
        events.cancelled(.block)
        #expect(log.written == [
            Written(.info, "cancelled action=report"),
            Written(.info, "completed action=report"),
            Written(.info, "confirmed action=block"),
            Written(.info, "cancelled action=block")
        ])
    }

    @Test("Its words: the menu's name, Report… for the form it opens, Block, and the question naming the person")
    func words() {
        #expect(String(localized: Look.labelWords) == "More options")
        #expect(String(localized: Look.reportWords) == "Report…")
        #expect(String(localized: Look.blockWords) == "Block")
        #expect(String(localized: Look.blockQuestion(name: "Asha")) == "Block Asha?")
    }

    @Test("VoiceOver hears the menu by its name, as a button, and the app's actions keep their own words")
    func accessibility() {
        #expect(AccessibilityWords(Look.labelAccessibility).label == "More options")
        let applied = AppliedAccessibilityReading.values(in: Self.menu())
        #expect(applied.contains(Look.labelAccessibility))
    }

    @Test("It offers Block only where the app can block")
    func offers() {
        #expect(Look.actions(canBlock: true) == [.report, .block])
        #expect(Look.actions(canBlock: false) == [.report])
    }

    @Test("It draws in each direction, in every theme", arguments: Theme.Family.allCases, ComponentDirection.directions)
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.menu().padding(20),
            width: 100,
            height: 100,
            family: family,
            direction: direction
        )
    }
}

/// A failure the app's report or block throws, as a network call does: declared at the top level, so the log names it
/// by its type and case alone.
enum FakeSafetyFailure: Error {
    case offline
}
