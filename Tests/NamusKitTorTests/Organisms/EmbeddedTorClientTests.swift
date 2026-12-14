import Foundation
import NamusKitCore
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

        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testProxy))
    }

    @Test func aFinishedBootstrapWaitsForTheProxyToListen() async {
        let harness = ClientHarness()
        await harness.client.start()
        harness.engine.progress(to: 100)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .starting(progress: 1))

        harness.engine.listen(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testProxy))
    }

    @Test func aStartWhileStartingOrReadyLeavesTheBootstrapAlone() async {
        let harness = ClientHarness()
        await harness.client.start()
        await harness.client.start()
        #expect(harness.engine.calls.count == 1)

        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testProxy))
        await harness.client.start()
        #expect(harness.engine.calls.count == 1)
        #expect(harness.client.state == .ready(testProxy))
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

    // MARK: Checks

    /// The harness brings a client to ready on its second check: the first sees the bootstrap under way, so the
    /// client is ready on the harness's tick and its next check is a whole `readyCheckInterval` after that. The
    /// tests that move the clock on from a ready client count on it.
    @Test func startReadyLeavesAWholeReadyCheckIntervalBeforeTheNextCheck() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            checkInterval: .seconds(1),
            readyCheckInterval: .seconds(10)
        ))
        await harness.startReady()
        await harness.clock.waitForSleepers(count: 1)

        #expect(harness.clock.now == TestInstant(offset: .seconds(1)))
        #expect(harness.clock.nextDeadline == TestInstant(offset: .seconds(11)))
    }

    @Test func aReadyClientChecksTheEngineOnlyEveryReadyCheckInterval() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            checkInterval: .seconds(1),
            readyCheckInterval: .seconds(10)
        ))
        await harness.startReady()
        harness.engine.listen(on: movedProxy)
        await harness.clock.waitForSleepers(count: 1)

        harness.clock.advance(by: .seconds(9))
        #expect(harness.clock.sleeperCount == 1)
        #expect(harness.client.state == .ready(testProxy))

        harness.clock.advance(by: .seconds(1))
        await waitForState(of: harness.client, .ready(movedProxy))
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

        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .ready(testProxy))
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

    @Test func anEngineThatEndsAfterATimeoutIsRestartedAndTheTimeoutStaysReported() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            timeout: .seconds(10),
            checkInterval: .seconds(5),
            initialRestartDelay: .seconds(2)
        ))
        await harness.client.start()
        await tick(harness.clock, by: .seconds(5))
        await tick(harness.clock, by: .seconds(5))
        await waitForState(of: harness.client, .failed(.bootstrapTimedOut))

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(5))
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.client.state == .failed(.bootstrapTimedOut))

        harness.clock.advance(by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)
        #expect(harness.engine.calls.map(\.isStart) == [true, true])
        #expect(harness.client.state == .failed(.bootstrapTimedOut))
    }

    // MARK: Restarts

    @Test func anEngineThatEndsBeforeReadyIsRestartedWithAGrowingDelayThenGivenUpOn() async {
        let harness = ClientHarness(policy: BootstrapPolicy(
            checkInterval: .seconds(1),
            maximumRestarts: 2,
            initialRestartDelay: .seconds(2)
        ))
        await harness.startAndWaitForTheFirstCheck()

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(1))
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.engine.calls.count == 1)
        harness.clock.advance(by: .seconds(1))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(3))
        #expect(harness.engine.calls.count == 2)
        #expect(harness.clock.sleeperCount == 1)
        harness.clock.advance(by: .seconds(1))
        await harness.engine.waitForCalls(count: 3)

        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))
        #expect(harness.engine.calls.count == 3)
        #expect(!harness.engine.calls.contains(.stop))
    }

    @Test func anEngineThatEndsAfterReadyIsRestartedToReadyAgain() async {
        let harness = ClientHarness(policy: BootstrapPolicy(maximumRestarts: 1, initialRestartDelay: .seconds(2)))
        await harness.startReady()

        harness.engine.exit()
        await harness.tickReadyCheck()
        await waitForState(of: harness.client, .starting(progress: 0))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)

        harness.engine.finishBootstrap(on: testProxy)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .ready(testProxy))

        // Ready again, so the count of restarts in a row starts over: one more is allowed.
        harness.engine.exit()
        await harness.tickReadyCheck()
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 3)
    }

    @Test func aStartAfterTheClientGaveUpCountsRestartsAfresh() async {
        let harness = ClientHarness(policy: BootstrapPolicy(maximumRestarts: 1, initialRestartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))

        await harness.client.start()
        #expect(harness.engine.calls.count == 3)
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.client.state == .starting(progress: 0))
        harness.clock.advance(by: .seconds(2))
        await harness.engine.waitForCalls(count: 4)
    }

    @Test func aRestartTheEngineRefusesCountsTowardsTheLimit() async {
        let harness = ClientHarness(policy: BootstrapPolicy(maximumRestarts: 1, initialRestartDelay: .seconds(2)))
        await harness.client.start()
        harness.engine.failStarts(with: .startFailed(code: -1))
        harness.engine.exit()
        await tick(harness.clock, by: .seconds(1))
        await tick(harness.clock, by: .seconds(2))
        await harness.engine.waitForCalls(count: 2)
        await tick(harness.clock, by: .seconds(1))
        await waitForState(of: harness.client, .failed(.engineExited))
    }

    @Test func aProxyThatMovesMovesTheState() async {
        let harness = ClientHarness()
        await harness.startReady()
        harness.engine.listen(on: movedProxy)
        await harness.tickReadyCheck()
        await waitForState(of: harness.client, .ready(movedProxy))
    }

    @Test func aProxyThatClosesTakesTheClientBackToStarting() async {
        let harness = ClientHarness()
        await harness.startReady()
        harness.engine.listen(on: nil)
        await harness.tickReadyCheck()
        await waitForState(of: harness.client, .starting(progress: 1))
    }
}

extension ScriptedTorEngine.Call {
    /// Whether the call is a start.
    var isStart: Bool {
        if case .start = self { true } else { false }
    }
}
