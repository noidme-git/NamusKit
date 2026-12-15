import Foundation
import NamusKitCore
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// A run is bounded however its lists fan out: one budget of actions and of time counts every list nested in it, the
/// time it waits on the person not counted, and a run its budget ends says so, once in the log and on the screen. A
/// change handler can't feed itself through another field's.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RunBudgetTests {
    static let increment = #"{ "do": "state.set", "path": "screen.count", "value": { "=": "screen.count + 1" } }"#

    /// A button whose list runs `three` three times: 3 `run` actions and 9 writes, 12 actions in all. Two fields
    /// whose `change` lists each write the other's state.
    static let project = MiniProject.home(
        extra: """
        "state": {
          "count": { "type": "integer", "initial": 0 },
          "first": { "type": "string", "initial": "" },
          "second": { "type": "string", "initial": "" },
          "changes": { "type": "integer", "initial": 0 }
        },
        "actions": { "three": [ \(increment), \(increment), \(increment) ] },
        """,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "run", "actions": "three" }, { "do": "run", "actions": "three" }, { "do": "run", "actions": "three" } ] } },
          { "type": "TextField", "props": { "text": { "bind": "screen.first" } }, "a11y": { "label": { "verbatim": "First" } },
            "on": { "change": [
              { "do": "state.set", "path": "screen.changes", "value": { "=": "screen.changes + 1" } },
              { "do": "state.set", "path": "screen.second", "value": { "=": "screen.first" } } ] } },
          { "type": "TextField", "props": { "text": { "bind": "screen.second" } }, "a11y": { "label": { "verbatim": "Second" } },
            "on": { "change": [
              { "do": "state.set", "path": "screen.changes", "value": { "=": "screen.changes + 1" } },
              { "do": "state.set", "path": "screen.first", "value": { "=": "screen.second" } } ] } }
        ] }
        """#
    )

    func start(actionsPerRun: Int) async throws -> (TestRun, ScreenSession) {
        var limits = RendererLimits.standard
        limits.actionsPerRun = actionsPerRun
        let run = try await TestRun.start(Self.project, limits: limits)
        return (run, try await run.top())
    }

    func budgetWarnings(_ run: TestRun) -> [LogEntry] {
        run.entries("renderer.actions").filter { $0.level == .warning && $0.message.hasPrefix("Ended a run") }
    }

    @Test func aRunWithinItsBudgetTakesEveryAction() async throws {
        let (run, session) = try await start(actionsPerRun: 12)
        let button = try #require(try run.resolve(["children", "0"], in: session)).0
        #expect(await run.run("tap", on: button, in: session))
        #expect(session.store.value(of: "count") == .integer(9))
        #expect(budgetWarnings(run).isEmpty)
        #expect(session.notice == nil)
    }

    /// One action past the budget: the run ends there, counted across the named lists it ran, and says so once, in
    /// the log and with the renderer's own words, so it never ends in silence.
    @Test func aRunPastItsBudgetEndsWhereTheBudgetDoes() async throws {
        let (run, session) = try await start(actionsPerRun: 11)
        let button = try #require(try run.resolve(["children", "0"], in: session)).0
        #expect(await run.run("tap", on: button, in: session))
        #expect(session.store.value(of: "count") == .integer(8))
        #expect(budgetWarnings(run).map(\.message) == ["Ended a run at actionsPerRun: it took the 11 actions one run may take"])
        #expect(session.notice == .failed)
    }

    /// Each tap is a run of its own, with a budget of its own.
    @Test func eachRunHasItsOwnBudget() async throws {
        let (run, session) = try await start(actionsPerRun: 12)
        let button = try #require(try run.resolve(["children", "0"], in: session)).0
        await run.run("tap", on: button, in: session)
        await run.run("tap", on: button, in: session)
        #expect(session.store.value(of: "count") == .integer(18))
    }

    /// A field's `change` writes the other field's state, whose `change` would write the first's: only a person's
    /// edit runs a `change`, never a `state.set`, so the edit runs one list and the loop never starts.
    @Test func aChangeHandlerWritingAnotherFieldDoesntRunThatFieldsChange() async throws {
        let (run, session) = try await start(actionsPerRun: 1_000)
        let field = try #require(try run.resolve(["children", "1"], in: session)).0
        let binding = try #require(field.properties.binding("text", as: String.self))
        binding.wrappedValue = "Hi"
        // The second field's write is the list's last action; a `change` it started would have been noted as it
        // started, before the write was seen.
        await run.until { session.store.value(of: "second") == .string("Hi") }
        #expect(session.store.value(of: "changes") == .integer(1))
        #expect(session.store.value(of: "first") == .string("Hi"))
        #expect(run.entries("renderer.actions").filter { $0.message.hasPrefix("Ran change") }.count == 1)
    }

    // MARK: Time

    /// A screen whose first button starts work and follows it with `then`, `catch` and `finally`, whose second starts
    /// the same work with nothing after it, and whose third waits on the person before it starts the work. The work
    /// states no timeout of its own, so it has the standard minute; the first and third write how it ended to
    /// `outcome`, and the first clears `busy` in its `finally`.
    static let timed = MiniProject.home(
        manifest: #""capabilities": ["work.run", "checkout.pay"]"#,
        extra: #""state": { "outcome": { "type": "string", "initial": "" }, "busy": { "type": "bool", "initial": false } },"#,
        body: #"""
        { "type": "VStack", "children": [
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "state.set", "path": "screen.busy", "value": true },
            { "do": "work.run", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "done" } ],
              "catch": [ { "do": "state.set", "path": "screen.outcome", "value": { "=": "\#(SystemFixture.kind)" } } ],
              "finally": [ { "do": "state.set", "path": "screen.busy", "value": false } ] } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "work.run" } ] } },
          { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [
            { "do": "checkout.pay" },
            { "do": "work.run", "then": [ { "do": "state.set", "path": "screen.outcome", "value": "done" } ] } ] } }
        ] }
        """#
    )

    /// A run of ``timed`` with a run's time of 10 seconds, its work held open by `work` and its wait on the person by
    /// `person`, its screen and its buttons. Only the clock's tick sleeps on the clock yet.
    func startTimed(work: HeldCalls<Value>, person: HeldCalls<Value>) async throws -> (TestRun, ScreenSession, [ResolvedNode]) {
        var limits = RendererLimits.standard
        limits.timePerRun = .seconds(10)
        let run = try await TestRun.start(Self.timed, allowing: ["work.run", "checkout.pay"], limits: limits, adding: { registry in
            registry.add(NamusKitLanguage.Capability("work.run", effects: [.storage]) { _ in try await work.call() })
            registry.add(NamusKitLanguage.Capability("checkout.pay", effects: [.money], timeout: .never) { _ in try await person.call() })
        })
        let session = try await run.top()
        await run.clock.waitForSleepers(count: 1)
        let buttons = try (0..<3).map { try #require(try run.resolve(["children", String($0)], in: session)).0 }
        return (run, session, buttons)
    }

    /// The edge of a run's time, 10 seconds, with and without steps after its work: the wait for the work is held to
    /// the time the run has left, not the minute the work has. Work that answers a moment before lets the run go on.
    /// At 10 seconds the run ends where it is: nothing after the work runs, not even its `finally`, the screen says it
    /// didn't work, the log says so once, and the node takes the next tap.
    @Test(arguments: [(Duration.milliseconds(9_999), 0), (.seconds(10), 0), (.milliseconds(9_999), 1), (.seconds(10), 1)])
    func aRunsTimeEndsItAtItsLimit(after elapsed: Duration, button index: Int) async throws {
        let work = HeldCalls<Value>()
        defer { work.answer(.null) }
        let (run, session, buttons) = try await startTimed(work: work, person: HeldCalls())
        let task = try #require(run.start("tap", on: buttons[index], in: session))
        await work.waitForArrivals(1)
        await run.clock.waitForSleepers(count: 2)
        #expect(run.clock.nextDeadline?.offset == .seconds(10))

        run.clock.advance(by: elapsed)
        let isWithin = elapsed < .seconds(10)
        if isWithin { work.answer(.null) }
        #expect(await run.ended(task))
        if isWithin {
            #expect(budgetWarnings(run).isEmpty)
            #expect(session.notice == nil)
            if index == 0 {
                #expect(session.store.value(of: "outcome") == .string("done"))
                #expect(session.store.value(of: "busy") == .bool(false))
            }
        } else {
            #expect(budgetWarnings(run).map(\.message) == ["Ended a run at timePerRun: it took the 10.0 seconds one run may take"])
            #expect(session.notice == .failed)
            #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == "work.run was cancelled" })
            if index == 0 {
                #expect(session.store.value(of: "outcome") == .string(""))
                #expect(session.store.value(of: "busy") == .bool(true))
            }
        }

        session.notice = nil
        let again = try #require(run.start("tap", on: buttons[index], in: session))
        await work.waitForArrivals(2)
        work.answer(.null)
        #expect(await run.ended(again))
    }

    /// A screen whose button starts a video call, which needs the camera and, reaching other people, runs one call at a
    /// time.
    static let videoCall = MiniProject.home(
        manifest: #""capabilities": ["video.call"]"#,
        body: #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "video.call" } ] } }"#
    )

    /// The camera's status comes in time, and the run's 10 seconds pass before the call that needed it starts: the call
    /// never starts, the run ends there and says so once, and the capability keeps no slot for the call that never
    /// started, so the next tap's call runs instead of being refused as busy for the rest of the session.
    @Test func aCallItsRunHasNoTimeLeftForTakesNoSlot() async throws {
        let clock = CancelHookClock()
        let permissions = HeldPermissions(heldStatuses: [.camera])
        let recorder = CapabilityRecorder()
        defer { permissions.statuses.answer(.authorized) }
        var limits = RendererLimits.standard
        limits.timePerRun = .seconds(10)
        let run = try await TestRun.start(Self.videoCall, allowing: ["video.call"], limits: limits, configure: { configuration in
            configuration.permissions = permissions
            configuration.stopwatch = Stopwatch(clock)
        }, adding: { registry in
            registry.add(NamusKitLanguage.Capability("video.call", effects: [.communication, .camera], permission: .camera) { invocation in
                try await recorder.call("video.call", invocation.arguments)
            })
        })
        let session = try await run.top()
        let button = try #require(try run.resolve([], in: session)).0
        await clock.base.waitForSleepers(count: 1)
        let first = try #require(run.start("tap", on: button, in: session))
        await permissions.statuses.waitForArrivals(1)
        await clock.base.waitForSleepers(count: 2)
        // As the runner stops timing the status, which came in time, the run's 10 seconds pass.
        clock.onNextCancelledSleep { clock.base.advance(by: .seconds(10)) }
        permissions.statuses.answer(.authorized)
        #expect(await run.ended(first))
        #expect(await recorder.calls.isEmpty)
        #expect(budgetWarnings(run).map(\.message) == ["Ended a run at timePerRun: it took the 10.0 seconds one run may take"])
        #expect(session.notice == .failed)
        #expect(run.runtime.runner.runningExclusive.isEmpty)

        session.notice = nil
        let second = try #require(run.start("tap", on: button, in: session))
        await permissions.statuses.waitForArrivals(2)
        permissions.statuses.answer(.authorized)
        #expect(await run.ended(second))
        #expect(await recorder.calls.count == 1)
        #expect(!run.entries("renderer.actions").contains { $0.message == "Refused video.call: busy" })
    }

    /// An hour waiting on the person doesn't count against the run's 10 seconds: the work after it is held to the
    /// run's whole time, and the run goes on to its end.
    @Test func theTimeARunWaitsOnThePersonDoesntCountAgainstIt() async throws {
        let work = HeldCalls<Value>()
        let person = HeldCalls<Value>()
        defer {
            work.answer(.null)
            person.answer(.null)
        }
        let (run, session, buttons) = try await startTimed(work: work, person: person)
        let task = try #require(run.start("tap", on: buttons[2], in: session))
        await person.waitForArrivals(1)
        run.clock.advance(by: .seconds(60 * 60))
        person.answer(.null)
        await work.waitForArrivals(1)
        await run.clock.waitForSleepers(count: 2)
        #expect(run.clock.nextDeadline.map { run.clock.now.duration(to: $0) } == .seconds(10))
        run.clock.advance(by: .milliseconds(9_999))
        work.answer(.null)
        #expect(await run.ended(task))
        #expect(session.store.value(of: "outcome") == .string("done"))
        #expect(budgetWarnings(run).isEmpty)
    }
}
