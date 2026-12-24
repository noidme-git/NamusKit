import Foundation
@testable import NamusKitRealtime
import NamusKitCoreTesting
import Testing

/// A change of network route, such as a private switch turned on, moves the connection off the old route at once:
/// what took the old route closes before anything opens on the new one, so nothing more goes out the old way.
@Suite(.timeLimit(.minutes(1)))
struct NetworkRouteChangeTests {
    @Test func theOpenSocketClosesBeforeOneOpensOnTheNewRoute() async throws {
        let harness = Harness()
        let old = try await harness.open()

        harness.server.changeNetworkRoute()
        let new = try await harness.server.nextSocket()
        #expect(old.isClosed)
        #expect(harness.connection.state == .connecting)

        new.accept()
        await harness.connection.waitUntil(.open)
        #expect(harness.server.sockets.count == 2)
    }

    @Test func messagesWaitingWhenTheRouteChangesGoOnTheNewRoute() async throws {
        let harness = Harness()
        let old = try await harness.open()
        old.setHoldsSends(true)
        let first = Task { try await harness.connection.send(.text("first")) }
        #expect(try await old.nextHeldSend() == .text("first"))
        let second = Task { try await harness.connection.send(.text("second")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        harness.server.changeNetworkRoute()
        let new = try await harness.server.nextSocket()
        #expect(old.isClosed)
        #expect(old.sentMessages.isEmpty)
        new.accept()

        try await first.value
        try await second.value
        #expect(new.sentMessages == [.text("first"), .text("second")])
    }

    @Test func anAttemptUnderWayStartsAgainOnTheNewRoute() async throws {
        let harness = Harness()
        await harness.connection.start()
        let first = try await harness.server.nextSocket()

        harness.server.changeNetworkRoute()
        let second = try await harness.server.nextSocket()
        #expect(await eventually { first.isClosed })
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func aHandoverUnderWayAndTheOldSocketBothClose() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let old = try await harness.openOnNetwork()
        harness.network?.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let handover = try await harness.server.nextSocket()

        harness.server.changeNetworkRoute()
        let new = try await harness.server.nextSocket()
        #expect(old.isClosed)
        #expect(await eventually { handover.isClosed })
        new.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func aDrainingSocketClosesAtOnce() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let old = try await harness.openOnNetwork()
        harness.network?.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let handover = try await harness.server.nextSocket()
        handover.accept()
        #expect(await eventually { await harness.connection.drainingSocketCount == 1 })
        #expect(old.isOpen)

        harness.server.changeNetworkRoute()
        let new = try await harness.server.nextSocket()
        #expect(old.isClosed)
        #expect(handover.isClosed)
        #expect(await harness.connection.drainingSocketCount == 0)
        new.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func aDrainingSocketClosesAtOnceWhileTheConnectionWaitsToRetry() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let old = try await harness.openOnNetwork()
        harness.network?.setPath(.cellular)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let handover = try await harness.server.nextSocket()
        handover.accept()
        #expect(await eventually { await harness.connection.drainingSocketCount == 1 })
        handover.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.connection.waitUntil { $0.isWaitingToRetry }

        harness.server.changeNetworkRoute()
        #expect(await eventually { old.isClosed })
        #expect(await harness.connection.drainingSocketCount == 0)
        #expect(harness.connection.state.isWaitingToRetry)
        #expect(harness.server.sockets.count == 2)
    }
}
