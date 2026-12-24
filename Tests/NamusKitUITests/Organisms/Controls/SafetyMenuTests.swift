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
        // A report the app cancelled writes nothing, and goes back to the sheet as it came.
        await #expect(throws: CancellationError.self) {
            try await Look.submit(reasonID: "fake", details: "", events: events) { _, _ in
                throw CancellationError()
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
        #expect(went == .went)
        #expect(blocked == 1)
        let failed = await Look.block(events: events) { throw FakeSafetyFailure.offline }
        #expect(failed == .failed)
        let cancelled = await Look.block(events: events) { throw CancellationError() }
        #expect(cancelled == .cancelled, "the app stopped it: no failure, and nothing written")
        #expect(log.written == [
            Written(.info, "completed action=block"),
            Written(.error, "failed action=block error=FakeSafetyFailure.offline")
        ])
    }

    /// Two confirmed blocks in a row ran the app's block twice, and the doc said the menu waited on it.
    @Test("While the app blocks, Block takes no taps and a second block is ignored; once it ends, Block works again")
    func oneBlockAtATime() {
        var state = SafetyMenuState()
        #expect(Look.isEnabled(.block, in: state))
        let started = state.startBlocking()
        #expect(started)
        #expect(!Look.isEnabled(.block, in: state), "Block takes no taps while it runs")
        #expect(Look.isEnabled(.report, in: state), "Report still does")
        let again = state.startBlocking()
        #expect(!again, "a second block while one runs is ignored")
        state.endBlocking(.went)
        #expect(Look.isEnabled(.block, in: state), "Block works again once it ends")
        #expect(!state.hasFailed)
        _ = state.startBlocking()
        state.endBlocking(.cancelled)
        #expect(!state.hasFailed, "a block the app cancelled is no failure")
        _ = state.startBlocking()
        state.endBlocking(.failed)
        #expect(state.hasFailed, "a failed block is said in the menu's alert")
        #expect(Look.isEnabled(.block, in: state), "and can be tried again")
    }

    @Test("Its words: Report… for the form it opens, Block, and the question naming the person")
    func words() {
        #expect(String(localized: Look.reportWords) == "Report…")
        #expect(String(localized: Look.blockWords) == "Block")
        #expect(String(localized: Look.blockQuestion(name: "Asha")) == "Block Asha?")
    }

    /// Its button said "More options", where every other ellipsis button says "More Actions" (owner, 23 Dec).
    @Test("VoiceOver hears the menu as More Actions, as every menu of more actions, and as a button")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.menu())
        #expect(applied.contains(OverflowMenuLook.accessibility()))
        #expect(AccessibilityWords(OverflowMenuLook.accessibility()).label == "More Actions")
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
