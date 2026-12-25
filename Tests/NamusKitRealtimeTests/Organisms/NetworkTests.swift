import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct NetworkTests {
    // MARK: Waiting for a network

    @Test func withNoNetworkTheConnectionWaitsForOneInsteadOfRetrying() async throws {
        let network = ScriptedNetworkMonitor(path: .unavailable)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        first.fail(with: .connectionFailed(.notConnectedToInternet))

        await harness.connection.waitUntil(.waitingForNetwork)
        #expect(await eventually { harness.clock.sleeperCount == 0 })
        harness.clock.advance(by: .seconds(60))
        #expect(harness.server.sockets.count == 1)
    }

    @Test func aNetworkComingBackEndsTheWaitAtOnce() async throws {
        let network = ScriptedNetworkMonitor(path: .unavailable)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        first.fail(with: .connectionFailed(.notConnectedToInternet))
        await harness.connection.waitUntil(.waitingForNetwork)

        network.setPath(.homeWiFi)
        let second = try await harness.server.nextSocket()
        #expect(harness.connection.state == .connecting)
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func losingTheNetworkWhileWaitingToRetryPausesTheRetries() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        await harness.fail(first)

        network.setPath(.unavailable)
        await harness.connection.waitUntil(.waitingForNetwork)
        #expect(await eventually { harness.clock.sleeperCount == 0 })
        harness.clock.advance(by: .seconds(60))
        #expect(harness.server.sockets.count == 1)
    }

    @Test func messagesWaitForTheNetworkToo() async throws {
        let network = ScriptedNetworkMonitor(path: .unavailable)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        first.fail(with: .connectionFailed(.notConnectedToInternet))
        await harness.connection.waitUntil(.waitingForNetwork)
        let sending = Task { try await harness.connection.send(.text("when there's a network")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        network.setPath(.cellular)
        let second = try await harness.server.nextSocket()
        second.accept()
        try await sending.value
        #expect(second.sentMessages == [.text("when there's a network")])
    }

    // MARK: Network changes

    @Test func aNetworkChangeWhileWaitingToRetryTriesAtOnce() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.backoff.initialDelay = .seconds(60)
        configuration.retryPolicy.backoff.maximumDelay = .seconds(60)
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(configuration: configuration, network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        harness.clock.advance(by: .seconds(5))
        await harness.fail(first)

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(1))
        _ = try await harness.server.nextSocket()
        #expect(harness.connection.state == .connecting)
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(15)] })
    }

    @Test func aNetworkChangeDoesNotCutShortAWaitTheServerAskedFor() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        harness.clock.advance(by: .seconds(5))
        await harness.fail(first, with: .handshakeRejected(statusCode: 503, retryAfter: .seconds(60)))
        harness.clock.advance(by: .seconds(10))

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 2)
        // The old timer has 49 seconds left too: wait for the one the held change sets.
        let started = harness.clock.startedSleepCount
        harness.clock.advance(by: .seconds(1))
        await harness.clock.waitForStartedSleeps(count: started + 1)
        #expect(harness.clock.pendingWaits == [.seconds(49)])
        #expect(harness.connection.state.retryReason == .handshakeRejected(statusCode: 503, retryAfter: .seconds(60)))
        harness.clock.advance(by: .seconds(49))
        _ = try await harness.server.nextSocket()
        #expect(harness.server.sockets.count == 2)
    }

    @Test func aNetworkChangeDoesNotLengthenAWaitTheServerAskedFor() async throws {
        // The clock reaches the wait's end at 65 seconds just as the connection writes that it waits it out, after it
        // has read the clock and before it sets its timer, as on a busy device: the next attempt still comes at 65.
        let clock = ManualClock()
        let moving = ClockMovingLogSink(moving: clock, by: .seconds(49), when: "Waiting out the server's Retry-After")
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network, clock: clock, alsoLoggingTo: moving)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        harness.clock.advance(by: .seconds(5))
        await harness.fail(first, with: .handshakeRejected(statusCode: 503, retryAfter: .seconds(60)))
        harness.clock.advance(by: .seconds(10))

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(1))
        _ = try await harness.server.nextSocket()
        #expect(harness.clock.now == TestInstant(offset: .seconds(65)))
    }

    @Test func aNetworkComingBackDoesNotCutShortAWaitTheServerAskedFor() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        await harness.fail(first, with: .handshakeRejected(statusCode: 429, retryAfter: .seconds(30)))

        network.setPath(.unavailable)
        await harness.connection.waitUntil(.waitingForNetwork)
        harness.clock.advance(by: .seconds(10))
        network.setPath(.homeWiFi)
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(20)) })
        #expect(harness.connection.state.isWaitingToRetry)
        #expect(harness.server.sockets.count == 1)
    }

    @Test func aNetworkChangeStartsAnAttemptStillOpeningAgainWithoutCountingIt() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        #expect(await eventually { network.watcherCount == 1 })
        harness.clock.advance(by: .seconds(5))

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        #expect(await eventually { first.isClosed })
        #expect(harness.connection.state == .connecting)
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(15)] })
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func aNewNetworkMustHoldForTheSettleTime() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        let first = try await harness.openOnNetwork()

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.clock.pendingWaits == [.seconds(1)])
        harness.clock.advance(by: .milliseconds(999))
        #expect(harness.server.sockets.count == 1)
        harness.clock.advance(by: .milliseconds(1))
        _ = try await harness.server.nextSocket()
        #expect(first.isOpen)
    }

    @Test func aNetworkThatFlipsBackWithinTheSettleTimeIsNoChange() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        let first = try await harness.openOnNetwork()

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        network.setPath(.homeWiFi)
        #expect(await eventually { harness.clock.sleeperCount == 0 })
        harness.clock.advance(by: .seconds(5))
        #expect(harness.server.sockets.count == 1)
        #expect(first.isOpen)
    }

    @Test func aNetworkSeenAgainKeepsTheTimeItFirstCame() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        _ = try await harness.openOnNetwork()

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .milliseconds(500))
        network.setPath(.cellular)
        #expect(await eventually { harness.clock.pendingWaits == [.milliseconds(500)] })
        harness.clock.advance(by: .milliseconds(500))
        _ = try await harness.server.nextSocket()
    }

    @Test func anotherNetworkOfTheSameKindIsAChange() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        _ = try await harness.openOnNetwork()

        network.setPath(.officeWiFi)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        _ = try await harness.server.nextSocket()
    }

    @Test func theSameNetworkBackAfterNoneIsAChange() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        let first = try await harness.openOnNetwork()

        network.setPath(.unavailable)
        network.setPath(.homeWiFi)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        _ = try await harness.server.nextSocket()
        #expect(first.isOpen)
        #expect(harness.connection.state == .open)
    }

    @Test func losingTheNetworkWhileOpenLeavesTheSocketAlone() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        let first = try await harness.openOnNetwork()

        network.setPath(.unavailable)
        harness.clock.advance(by: .seconds(60))
        try await harness.connection.send(.text("still going"))
        #expect(first.sentMessages == [.text("still going")])
        #expect(harness.connection.state == .open)
    }

    @Test func stoppingStopsWatchingTheNetwork() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        _ = try await harness.openOnNetwork()

        await harness.connection.stop()
        #expect(await eventually { network.watcherCount == 0 })
    }
}
