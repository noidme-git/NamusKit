import Foundation
import NamusKitTesting
@testable import NamusKitTor
import Testing

/// A client running a scripted engine on a hand-moved clock: its bootstrap, timeouts, restarts and stops.
@Suite(.timeLimit(.minutes(1)))
struct EmbeddedTorClientTests {
    // MARK: Starting

    @Test func aClientIsOffUntilItsStarted() {
        let harness = ClientHarness()
        #expect(harness.client.state == .off)
        #expect(harness.engine.calls.isEmpty)
    }

    @Test func aStartFollowsTheBootstrapToReady() async {
        let harness = ClientHarness(socksPort: 9150)
        await harness.client.start()
        #expect(harness.engine.calls == [.start(dataDirectory: testDataDirectory, socksPort: 9150)])
        #expect(harness.client.state == .starting(progress: 0))

        harness.engine.progress(to: 40)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 0.4))

        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testRoute))
    }

    @Test func aFinishedBootstrapWaitsForTheProxyToListen() async {
        let harness = ClientHarness()
        await harness.client.start()
        harness.engine.progress(to: 100)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 1))

        harness.engine.listen(on: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testRoute))
    }

    @Test func aStartWhileStartingOrReadyLeavesTheBootstrapAlone() async {
        let harness = ClientHarness()
        await harness.client.start()
        await harness.client.start()
        #expect(harness.engine.calls.count == 1)

        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testRoute))
        await harness.client.start()
        #expect(harness.engine.calls.count == 1)
        #expect(harness.client.state == .ready(testRoute))
    }

    @Test func aStartTheEngineRefusesIsReportedAndCanBeTriedAgain() async {
        let harness = ClientHarness()
        harness.engine.failStarts(with: .startFailed(code: -7))
        await harness.client.start()
        #expect(harness.client.state == .failed(.startFailed(code: -7)))
        #expect(harness.clock.sleeperCount == 0)

        await harness.client.start()
        #expect(harness.engine.calls.count == 2)
        #expect(harness.client.state == .starting(progress: 0))
    }

    // MARK: Timeouts

    @Test func aSlowBootstrapIsReportedAndGoesOnToReady() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        harness.engine.progress(to: 30)
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        #expect(!harness.engine.calls.contains(.stop))

        harness.engine.progress(to: 60)
        await tick(harness.clock, by: .seconds(5))
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.client.state == .failed(.bootstrapTimedOut))

        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testRoute))
    }

    @Test func aStartAfterATimeoutGivesTheSameBootstrapMoreTime() async {
        let harness = ClientHarness(policy: BootstrapPolicy(timeout: .seconds(10), checkInterval: .seconds(5)))
        await harness.client.start()
        harness.engine.progress(to: 50)
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))

        await harness.client.start()
        #expect(harness.engine.calls.count == 1)
        #expect(harness.client.state == .starting(progress: 0.5))

        await tick(harness.clock, by: .seconds(5))
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.client.state == .starting(progress: 0.5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
    }

    @Test func aStopTimeoutStopsTheEngine() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            timeout: .seconds(10),
            afterTimeout: .stop,
            checkInterval: .seconds(5)
        ))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))
        await harness.engine.waitForCalls(count: 2)
        #expect(harness.engine.calls.last == .stop)

        await harness.client.start()
        #expect(harness.engine.calls.count == 3)
        #expect(harness.client.state == .starting(progress: 0))
    }

    // MARK: Restarts

    @Test func anEngineThatEndsBeforeReadyIsRestartedThenGivenUpOn() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            checkInterval: .seconds(1),
            restartLimit: 2,
            restartDelay: .seconds(2)
        ))
        await harness.client.start()

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(4))
        await harness.engine.waitForCalls(count: 3)

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))
        #expect(harness.engine.calls.count == 3)
        #expect(!harness.engine.calls.contains(.stop))
    }

    @Test func anEngineThatEndsAfterReadyIsRestartedToReadyAgain() async {
        let harness = ClientHarness(policy: BootstrapPolicy(restartLimit: 1, restartDelay: .seconds(2)))
        await harness.startReady()

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 0))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testRoute))

        // Ready again, so the count of restarts in a row starts over: one more is allowed.
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 3)
    }

    @Test func aRestartTheEngineRefusesCountsTowardsTheLimit() async {
        let harness = ClientHarness(policy: BootstrapPolicy(restartLimit: 1, restartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.failStarts(with: .startFailed(code: -1))
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))
    }

    @Test func aProxyThatMovesMovesTheRoute() async {
        let harness = ClientHarness()
        await harness.startReady()
        let moved = TorRoute(proxy: .loopback(port: 39_052))
        harness.engine.listen(on: moved.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(moved))
    }

    @Test func aProxyThatClosesTakesTheClientBackToStarting() async {
        let harness = ClientHarness()
        await harness.startReady()
        harness.engine.listen(on: nil)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 1))
    }

    // MARK: Stopping

    @Test func aStopStopsTheEngineAndTheChecks() async {
        let harness = ClientHarness()
        await harness.startReady()
        await harness.client.stop()
        #expect(harness.client.state == .off)
        #expect(harness.engine.calls.last == .stop)

        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        harness.clock.advance(by: .seconds(10))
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

    // MARK: Waiting for the route

    @Test func theRouteWaitsForTheBootstrap() async throws {
        let harness = ClientHarness()
        await harness.client.start()
        let route = Task { try await harness.client.route() }
        harness.engine.finishBootstrap(port: testRoute.proxy.port)
        await tick(harness.clock, by: .seconds(1))
        #expect(try await route.value == testRoute)
    }

    @Test func theRouteFailsWhenTheClientStopsWhileItWaits() async {
        let harness = ClientHarness()
        await harness.client.start()
        let route = Task { try await harness.client.route() }
        await harness.client.stop()
        await #expect(throws: TorError.notRunning) { try await route.value }
    }
}

extension ScriptedTorEngine.Call {
    /// Whether the call is a start.
    var isStart: Bool {
        if case .start = self { true } else { false }
    }
}
