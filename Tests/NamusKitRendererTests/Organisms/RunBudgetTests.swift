import Foundation
import NamusKitCore
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// A run is bounded however its lists fan out: one budget of actions counts every list nested in it, and a change
/// handler can't feed itself through another field's.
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
    }

    /// One action past the budget: the run ends there, counted across the named lists it ran, and says so once.
    @Test func aRunPastItsBudgetEndsWhereTheBudgetDoes() async throws {
        let (run, session) = try await start(actionsPerRun: 11)
        let button = try #require(try run.resolve(["children", "0"], in: session)).0
        #expect(await run.run("tap", on: button, in: session))
        #expect(session.store.value(of: "count") == .integer(8))
        #expect(budgetWarnings(run).map(\.message) == ["Ended a run: it took the 11 actions one run may take"])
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
}
