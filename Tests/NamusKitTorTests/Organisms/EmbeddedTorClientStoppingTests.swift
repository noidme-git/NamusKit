import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor
import Testing

/// A client's stops, a stop overtaking a start or a restart, a client released while it runs, and the waits for its
/// proxy.
@Suite(.timeLimit(.minutes(1)))
struct EmbeddedTorClientStoppingTests {
    // MARK: Stopping

    @Test func aStopStopsTheEngineAndTheChecks() async {
        let harness = ClientHarness()
        await harness.startReady()
        await harness.clock.waitForSleepers(count: 1)
        await harness.client.stop()
        #expect(harness.client.state == .off)
        #expect(harness.engine.calls.last == .stop)
        #expect(harness.clock.sleeperCount == 0)
    }

    @Test func aStopDuringARestartsDelayCancelsTheRestart() async {
        let harness = ClientHarness(policy: BootstrapPolicy(initialRestartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await harness.clock.waitForSleepers(count: 1)

        await harness.client.stop()
        #expect(harness.clock.sleeperCount == 0)
        harness.clock.advance(by: .seconds(10))
        #expect(harness.engine.calls.map(\.isStart) == [true, false])
        #expect(harness.client.state == .off)
    }

    @Test func aStopWhileOffCallsNothing() async {
        let harness = ClientHarness()
        await harness.client.stop()
        #expect(harness.engine.calls.isEmpty)
    }

    @Test func aStopAfterAFailureStillStopsTheEngine() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(1), checkInterval: .seconds(1)))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        await harness.client.stop()
        #expect(harness.engine.calls.last == .stop)
        #expect(harness.client.state == .off)
    }

    @Test func aStopDuringAStartWaitsForItAndLeavesTheClientOff() async {
        let harness = ClientHarness()
        harness.engine.holdStarts()
        let starting = Task { await harness.client.start() }
        await harness.engine.waitForCalls(count: 1)
        let stopping = Task { await harness.client.stop() }
        await waitForState(of: harness.client, .off)
        #expect(harness.engine.calls.count == 1)

        harness.engine.releaseStarts()
        await starting.value
        await stopping.value
        #expect(harness.engine.calls.map(\.isStart) == [true, false])
        #expect(harness.client.state == .off)
        #expect(harness.clock.sleeperCount == 0)
    }

    @Test func aSecondStopReturnsOnlyOnceTheEngineHasStopped() async {
        let sink = SignallingLogSink()
        let engine = ScriptedTorEngine()
        let client = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            clock: ManualClock(),
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        engine.holdStarts()
        let starting = Task { await client.start() }
        await engine.waitForCalls(count: 1)
        let firstStop = Task { await client.stop() }
        await waitForState(of: client, .off)
        Task {
            await sink.waitForEntry(containing: "Already off; waiting for the engine's last call")
            engine.releaseStarts()
        }

        await client.stop()
        #expect(engine.calls.map(\.isStart) == [true, false])

        engine.releaseStarts()
        await starting.value
        await firstStop.value
    }

    @Test func aStopAndAStartDuringAStartReachTheEngineInOrder() async {
        let harness = ClientHarness()
        harness.engine.holdStarts()
        let first = Task { await harness.client.start() }
        await harness.engine.waitForCalls(count: 1)
        let stopping = Task { await harness.client.stop() }
        await waitForState(of: harness.client, .off)
        let second = Task { await harness.client.start() }
        await waitForState(of: harness.client, .starting(progress: 0))
        #expect(harness.engine.calls.count == 1)

        harness.engine.releaseStarts()
        await first.value
        await stopping.value
        await second.value
        #expect(harness.engine.calls.map(\.isStart) == [true, false, true])
        #expect(harness.client.state == .starting(progress: 0))
    }

    @Test func aStartAfterAStopStartsTheEngineAgain() async {
        let harness = ClientHarness()
        await harness.startReady()
        await harness.client.stop()
        await harness.client.start()
        #expect(harness.engine.calls.map(\.isStart) == [true, false, true])
        #expect(harness.client.state == .starting(progress: 0))
    }

    @Test func aClientReleasedWhileRunningStopsItsEngine() async {
        let engine = ScriptedTorEngine()
        let clock = ManualClock()
        var client: EmbeddedTorClient? = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            clock: clock
        )
        await client?.start()
        await clock.waitForSleepers(count: 1)
        client = nil

        await engine.waitForCalls(count: 2)
        #expect(client == nil)
        #expect(engine.calls.map(\.isStart) == [true, false])
    }

    // MARK: Waiting for the proxy

    @Test func theProxyWaitsForTheBootstrap() async throws {
        let harness = ClientHarness()
        await harness.client.start()
        let proxy = Task { try await harness.client.proxy() }
        await harness.client.waitForWatchers(count: 1)
        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        #expect(try await proxy.value == testProxy)
    }

    @Test func theProxyFailsWhenTheClientStopsWhileItWaits() async {
        let harness = ClientHarness()
        await harness.client.start()
        let proxy = Task { try await harness.client.proxy() }
        await harness.client.waitForWatchers(count: 1)
        #expect(harness.client.state == .starting(progress: 0))
        await harness.client.stop()
        await #expect(throws: TorError.notRunning) { try await proxy.value }
    }
}
