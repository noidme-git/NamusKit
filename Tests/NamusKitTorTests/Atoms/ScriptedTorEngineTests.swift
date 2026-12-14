import Foundation
@testable import NamusKitTor
import Testing

/// What the client tests count on from the scripted engine: a start has its effect on the engine by the time a test
/// learns of it, so a change the test makes then is never undone by the start it waited for.
@Suite(.timeLimit(.minutes(1)))
struct ScriptedTorEngineTests {
    /// A test waits for the start, then ends the engine's run, as the restart tests do: the run stays ended.
    @Test func anExitAfterTheStartWasSeenOutlastsTheStart() async {
        let engine = ScriptedTorEngine()
        let starting = Task { try await engine.start(dataDirectory: testDataDirectory, socksPort: 0) }
        await engine.waitForCalls(count: 1)
        engine.exit()
        _ = await starting.result
        #expect(!engine.status().isRunning)
    }

    /// A held start has its effect as it's released, not later on the start's own task.
    @Test func aHeldStartHasStartedTheEngineOnceItsReleaseReturns() async {
        let engine = ScriptedTorEngine()
        engine.holdStarts()
        let starting = Task { try await engine.start(dataDirectory: testDataDirectory, socksPort: 0) }
        await engine.waitForCalls(count: 1)
        #expect(!engine.status().isRunning)
        engine.releaseStarts()
        #expect(engine.status().isRunning)
        _ = await starting.result
    }
}
