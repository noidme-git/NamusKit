import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitTor
import Synchronization
import Testing

/// Every operation in this kit that starts or stops Tor, changes state, decides (a timeout, a restart, a refusal, a
/// session made or reused) or fails writes to the log it's given: at the level docs/KITS.md sets, under its part's
/// category, and never with the proxy's address or port, the data directory, a host, or an isolation key.
///
/// The tests drive the template, so they sit with the templates.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    /// Text no entry may carry: the data directory, the proxy's host and ports, and the isolation key.
    static let personalText = ["alice", "/private", "127.0.0.1", "39051", "39052", "9150", "example"]

    // MARK: The embedded client

    @Test func aClientLogsItsLife() async {
        let harness = ClientHarness(socksPort: 9150)
        await harness.client.start()
        harness.engine.progress(to: 40)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 0.4))
        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testProxy))
        await harness.client.start()
        await harness.client.stop()
        await harness.client.stop()

        expectEntry(harness.sink, .info, "tor", "Starting")
        expectEntry(harness.sink, .debug, "tor", "Now starting")
        expectEntry(harness.sink, .debug, "tor", "The engine started; following its bootstrap")
        expectEntry(harness.sink, .debug, "tor", "Bootstrap at 40%")
        expectEntry(harness.sink, .info, "tor", "Ready in ")
        expectEntry(harness.sink, .debug, "tor", "Now ready")
        expectEntry(harness.sink, .debug, "tor", "Already ready; the start changes nothing")
        expectEntry(harness.sink, .info, "tor", "Stopping, from ready")
        expectEntry(harness.sink, .debug, "tor", "Now off")
        expectEntry(harness.sink, .debug, "tor", "The engine stopped")
        expectEntry(harness.sink, .debug, "tor", "Already off; the stop changes nothing")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsAStartTheEngineRefuses() async {
        let harness = ClientHarness()
        harness.engine.failStarts(with: .startFailed(code: -7))
        await harness.client.start()

        expectEntry(harness.sink, .error, "tor", "The engine didn't start: TorError.startFailed -7")
        expectEntry(harness.sink, .debug, "tor", "Now failed")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsATimeoutItKeepsTryingAfter() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        harness.engine.progress(to: 30)
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        await harness.client.start()
        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testProxy))
        await harness.client.stop()

        expectEntry(
            harness.sink,
            .warning,
            "tor",
            "Not ready within 10.0 seconds, at 30%: reported; the bootstrap goes on"
        )
        expectEntry(
            harness.sink,
            .info,
            "tor",
            "Starting again: the bootstrap under way goes on, for another 10.0 seconds"
        )
        expectEntry(harness.sink, .info, "tor", "Ready in ")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsReadinessAfterItsTimeout() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testProxy))
        await harness.client.stop()

        expectEntry(harness.sink, .notice, "tor", ", after its timeout")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsATimeoutThatStopsTheEngine() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            timeout: .seconds(10),
            afterTimeout: .stop,
            checkInterval: .seconds(5)
        ))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await harness.engine.waitForCalls(count: 2)

        expectEntry(harness.sink, .error, "tor", "Not ready within 10.0 seconds, at 0%: stopping the engine")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsRestartsAndGivingUp() async {
        let harness = ClientHarness(policy: BootstrapPolicy(maximumRestarts: 2, initialRestartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.failStarts(with: .startFailed(code: -1))
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(4))
        await harness.engine.waitForCalls(count: 3)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))

        expectEntry(
            harness.sink,
            .warning,
            "tor",
            "The engine's run ended on its own, before it was ready; restart 1 of 2 in 2.0 seconds"
        )
        expectEntry(harness.sink, .debug, "tor", "The engine started again")
        expectEntry(harness.sink, .warning, "tor", "The engine didn't start again: TorError.startFailed -1")
        expectEntry(
            harness.sink,
            .error,
            "tor",
            "The engine's run ended on its own after 2 restart(s) in a row; giving up"
        )
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsAProxyThatMovesOrCloses() async {
        let harness = ClientHarness()
        await harness.startReady()
        harness.engine.listen(on: movedProxy)
        await harness.tickReadyCheck()
        await waitForState(of: harness.client, .ready(movedProxy))
        harness.engine.listen(on: nil)
        await harness.tickReadyCheck()
        await waitForState(of: harness.client) { !$0.isReady }

        expectEntry(harness.sink, .notice, "tor", "The proxy moved")
        expectEntry(harness.sink, .warning, "tor", "The proxy stopped accepting connections; waiting for it again")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsStopsThatOvertakeStarts() async {
        let harness = ClientHarness()
        harness.engine.holdStarts()
        let first = Task { await harness.client.start() }
        await harness.engine.waitForCalls(count: 1)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await harness.client.stop() }
            await waitForState(of: harness.client, .off)
            group.addTask { await harness.client.start() }
            await waitForState(of: harness.client, .starting(progress: 0))
            group.addTask { await harness.client.stop() }
            await waitForState(of: harness.client, .off)
            harness.engine.releaseStarts()
            await first.value
        }

        expectEntry(harness.sink, .debug, "tor", "A stop came while the engine started; it stops next")
        expectEntry(harness.sink, .debug, "tor", "A stop overtook the start before it reached the engine")
        expectNothingPersonal(harness.sink)
    }

    @Test func aClientLogsAStopThatWaitsForAnEarlierOne() async {
        let sink = SignallingLogSink()
        let memory = InMemoryLogSink()
        let engine = ScriptedTorEngine()
        let client = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            clock: ManualClock(),
            log: Log(category: "test", sink: FanOutLogSink([sink, memory]), minimumLevel: .debug)
        )
        engine.holdStarts()
        let starting = Task { await client.start() }
        await engine.waitForCalls(count: 1)
        let firstStop = Task { await client.stop() }
        await waitForState(of: client, .off)
        let secondStop = Task { await client.stop() }
        await sink.waitForEntry(containing: "Already off; waiting for the engine's last call")
        engine.releaseStarts()
        await starting.value
        await firstStop.value
        await secondStop.value

        expectEntry(memory, .debug, "tor", "Already off; waiting for the engine's last call")
        expectNothingPersonal(memory)
    }

    @Test func aClientLogsItsReleaseWhileRunning() async {
        let sink = InMemoryLogSink()
        let engine = ScriptedTorEngine()
        let clock = ManualClock()
        var client: EmbeddedTorClient? = EmbeddedTorClient(
            engine: engine,
            dataDirectory: testDataDirectory,
            clock: clock,
            log: Log(category: "test", sink: sink, minimumLevel: .debug)
        )
        await client?.start()
        await clock.waitForSleepers(count: 1)
        client = nil
        await engine.waitForCalls(count: 2)

        #expect(client == nil)
        expectEntry(sink, .notice, "tor", "Released while starting; stopping the engine")
        expectNothingPersonal(sink)
    }
}
