import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HandoverTests {
    /// Opens a connection on home Wi-Fi, moves the device to cellular, and returns the old socket and the new one,
    /// which the connection is opening while the old one still carries the traffic.
    private func startHandover(_ harness: Harness) async throws -> (old: ScriptedSocket, new: ScriptedSocket) {
        let old = try await harness.openOnNetwork()
        harness.network?.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let new = try await harness.server.nextSocket()
        return (old, new)
    }

    /// Accepts the new socket, and returns once the connection has moved its traffic to it.
    private func completeHandover(_ harness: Harness, to socket: ScriptedSocket) async {
        socket.accept()
        #expect(await eventually { await harness.connection.drainingSocketCount == 1 })
    }

    @Test func aNetworkChangeOpensANewSocketBeforeClosingTheOldOne() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        #expect(old.isOpen)
        #expect(harness.connection.state == .open)

        await completeHandover(harness, to: new)
        #expect(old.isOpen)
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.clock.pendingWaits == [.seconds(2)])
        harness.clock.advance(by: .seconds(2))
        #expect(await eventually { old.isClosed })
        #expect(new.isOpen)
        #expect(harness.connection.state == .open)
        #expect(await harness.connection.drainingSocketCount == 0)
    }

    @Test func messagesGoOnTheOldSocketUntilTheNewOneIsReady() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        try await harness.connection.send(.text("before"))

        await completeHandover(harness, to: new)
        try await harness.connection.send(.text("after"))
        #expect(old.sentMessages == [.text("before")])
        #expect(new.sentMessages == [.text("after")])
    }

    @Test func theOldSocketKeepsDeliveringWhileItDrains() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        await completeHandover(harness, to: new)
        old.deliver(.text("late, on the old socket"))
        new.deliver(.text("on the new socket"))

        var messages = harness.connection.messages().makeAsyncIterator()
        let first = try #require(await messages.next())
        let second = try #require(await messages.next())
        #expect(Set([first, second]) == [.text("late, on the old socket"), .text("on the new socket")])
    }

    @Test func whenTheNewSocketFailsTheOldOneCarriesOn() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        new.fail(with: .connectionFailed(.cannotConnectToHost))

        #expect(await eventually { old.pingCount == 1 })
        try await harness.connection.send(.text("still on the old socket"))
        #expect(old.sentMessages == [.text("still on the old socket")])
        #expect(harness.connection.state == .open)
        #expect(harness.server.sockets.count == 2)
    }

    @Test func aFailedHandoverIsTriedAgainUnderTheRetryPolicy() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        new.fail(with: .connectionFailed(.cannotConnectToHost))
        #expect(await eventually { old.pingCount == 1 })
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(1)] })

        harness.clock.advance(by: .seconds(1))
        let again = try await harness.server.nextSocket()
        await completeHandover(harness, to: again)
        try await harness.connection.send(.text("on cellular"))
        #expect(again.sentMessages == [.text("on cellular")])
        #expect(old.sentMessages.isEmpty)
    }

    @Test func anOldSocketWhoseNetworkIsGoneIsFoundOnceTheHandoverFails() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.backoff.initialDelay = .seconds(20)
        configuration.retryPolicy.backoff.maximumDelay = .seconds(20)
        let harness = Harness(configuration: configuration, network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        old.setAnswersPings(false)
        new.fail(with: .connectionFailed(.cannotConnectToHost))
        #expect(await eventually { old.pingCount == 1 })
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(15), .seconds(20)] })

        harness.clock.advance(by: .seconds(15))
        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(old.isClosed)
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(20)] })
    }

    @Test func whenTheOldSocketDropsTheNewOneTakesOverAndNothingIsLost() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        old.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.connection.waitUntil(.connecting)
        let sending = Task { try await harness.connection.send(.text("queued during the switch")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })
        #expect(harness.server.sockets.count == 2)

        new.accept()
        await harness.connection.waitUntil(.open)
        try await sending.value
        #expect(new.sentMessages == [.text("queued during the switch")])
        #expect(old.sentMessages.isEmpty)
    }

    @Test func theNewSocketIsAuthenticatedBeforeTrafficMoves() async throws {
        let authenticator = ChallengeAuthenticator()
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(authenticator: authenticator, network: network)
        await harness.connection.start()
        let old = try await harness.server.nextSocket()
        old.accept()
        old.deliver(.text("nonce-1"))
        await harness.connection.waitUntil(.open)
        #expect(await eventually { network.watcherCount == 1 })
        harness.clock.advance(by: .seconds(5))

        network.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let new = try await harness.server.nextSocket()
        new.accept()
        try await harness.connection.send(.text("during"))
        new.deliver(.text("nonce-2"))
        #expect(await eventually { await harness.connection.drainingSocketCount == 1 })
        try await harness.connection.send(.text("after"))

        #expect(old.sentMessages == [.text("response:nonce-1"), .text("during")])
        #expect(new.sentMessages == [.text("response:nonce-2"), .text("after")])
        #expect(authenticator.runs.value == 2)
    }

    @Test func aSecondChangeDuringAHandoverStartsItAgainOnTheNewestNetwork() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        let (old, abandoned) = try await startHandover(harness)
        harness.clock.advance(by: .seconds(4))

        network.setPath(.officeWiFi)
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(1))
        let newest = try await harness.server.nextSocket()
        #expect(await eventually { abandoned.isClosed })
        await completeHandover(harness, to: newest)
        try await harness.connection.send(.text("on office Wi-Fi"))

        #expect(newest.sentMessages == [.text("on office Wi-Fi")])
        #expect(old.sentMessages.isEmpty)
    }

    @Test func anOldSocketThatFailsWhileDrainingIsJustClosed() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        await completeHandover(harness, to: new)

        old.fail(with: .connectionFailed(.networkConnectionLost))
        #expect(await eventually { await harness.connection.drainingSocketCount == 0 })
        #expect(old.isClosed)
        #expect(harness.connection.state == .open)
        #expect(harness.server.sockets.count == 2)
    }

    @Test func theStateStaysOpenThroughAHandover() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)
        var updates = harness.connection.stateUpdates().makeAsyncIterator()
        await completeHandover(harness, to: new)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(2))
        #expect(await eventually { old.isClosed })

        await harness.connection.stop()
        #expect(await updates.next() == .open)
        #expect(await updates.next() == .closed(.stopped))
    }

    @Test func stoppingDuringAHandoverClosesBothSockets() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let (old, new) = try await startHandover(harness)

        await harness.connection.stop()
        #expect(await eventually { new.isClosed })
        #expect(old.isClosed)
        #expect(harness.connection.state == .closed(.stopped))
    }
}
