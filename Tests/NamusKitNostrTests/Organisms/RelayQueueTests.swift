import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay queues: control messages across reconnects, and the updates and notices waiting for slow readers.
@Suite(.timeLimit(.minutes(1)))
struct RelayQueueTests {
    @Test func aCloseFollowsARequestStillQueuedAcrossAReconnect() async throws {
        let harness = RelayHarness()
        let first = try await harness.open()
        first.setHoldsSends(true)
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        let request = ClientMessage.request(subscriptionID: "all", filters: [Filter()])
        let held = try await first.nextHeldSend()
        #expect(try ClientMessage(parsing: #require(held.text)) == request)

        // The REQ's write fails with the socket: it stays queued for the next one.
        first.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        first.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }
        await harness.relay.unsubscribe(subscription)

        #expect(await eventually { harness.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        #expect(try await second.nextClientMessage() == request)
        #expect(try await second.nextClientMessage() == .close(subscriptionID: "all"))
    }

    @Test func subscribingAgainWhileACloseIsQueuedEndsOpen() async throws {
        let harness = RelayHarness()
        let first = try await harness.open()
        let old = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await first.nextClientMessage()
        first.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }
        await harness.relay.unsubscribe(old)
        let new = try await harness.relay.subscribe(to: [Filter(kinds: [.reaction])], id: "all")

        #expect(await eventually { harness.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        let request = ClientMessage.request(subscriptionID: "all", filters: [Filter(kinds: [.reaction])])
        // Restored, closed by the queued CLOSE, then opened again: the last word is a REQ.
        #expect(try await second.nextClientMessage() == request)
        #expect(try await second.nextClientMessage() == .close(subscriptionID: "all"))
        #expect(try await second.nextClientMessage() == request)
        withExtendedLifetime(new) {}
    }

    @Test func aSubscriptionMadeWhileTheSocketOpensGoesOutOnce() async throws {
        let harness = RelayHarness()
        await harness.relay.start()
        let early = try await harness.relay.subscribe(to: [Filter(kinds: [.metadata])], id: "early")
        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.relay.waitUntil { $0 == .open }
        let probe = try await harness.relay.subscribe(to: [Filter()], id: "probe")

        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "early", filters: [Filter(kinds: [.metadata])]))
        // Nothing comes between: the subscription made after it went out once.
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "probe", filters: [Filter()]))
        withExtendedLifetime((early, probe)) {}
    }

    @Test func aSubscriptionMadeAfterTheSocketsSetupRestoredWhatItHadGoesOutOnceItOpens() async throws {
        let harness = RelayHarness(
            credentials: [alice],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(5)
            )
        )
        let early = try await harness.relay.subscribe(to: [Filter(kinds: [.metadata])], id: "early")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        // The socket's setup has taken what it restores, and waits for a challenge that doesn't come.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(5)) })
        let late = try await harness.relay.subscribe(to: [Filter(kinds: [.reaction])], id: "late")
        harness.clock.advance(by: .seconds(5))

        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "early", filters: [Filter(kinds: [.metadata])]))
        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "late", filters: [Filter(kinds: [.reaction])]))
        let probe = try await harness.relay.subscribe(to: [Filter()], id: "probe")
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "probe", filters: [Filter()]))
        withExtendedLifetime((early, late, probe)) {}
    }

    @Test func aSlowReaderKeepsTheNewestUpdatesUpToTheCapacity() async throws {
        var configuration = Relay.Configuration.testing
        configuration.updateQueueCapacity = 2
        let logs = InMemoryLogSink()
        let harness = RelayHarness(configuration: configuration, log: Log(category: "tests", sink: logs))
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        let probe = try await harness.relay.subscribe(to: [Filter()], id: "probe")
        _ = try await socket.nextClientMessage()
        _ = try await socket.nextClientMessage()

        let events = try (1...4).map { try makeEvent("event \($0)") }
        for event in events {
            socket.deliver(.event(subscriptionID: "all", event))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: "probe"))
        var probeUpdates = probe.makeAsyncIterator()
        #expect(await probeUpdates.next() == .endOfStoredEvents)

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(events[2], relay: relayURL))
        #expect(await updates.next() == .event(events[3], relay: relayURL))
        #expect(logs.entries.contains { $0.message.contains("dropping its oldest updates") })
    }

    @Test func unreadNoticesAreBounded() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let probe = try await harness.relay.subscribe(to: [Filter()], id: "probe")
        _ = try await socket.nextClientMessage()

        for number in 0..<100 {
            socket.deliver(.notice("notice \(number)"))
        }
        socket.deliver(.endOfStoredEvents(subscriptionID: "probe"))
        var probeUpdates = probe.makeAsyncIterator()
        #expect(await probeUpdates.next() == .endOfStoredEvents)

        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "notice \(100 - Relay.noticeQueueCapacity)")
    }

    @Test func unsubscribingAReplacedSubscriptionLeavesTheNewOneOpen() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let old = try await harness.relay.subscribe(to: [Filter(kinds: [.textNote])], id: "feed")
        _ = try await socket.nextClientMessage()
        let new = try await harness.relay.subscribe(to: [Filter(kinds: [.textNote])], id: "feed")
        _ = try await socket.nextClientMessage()

        await harness.relay.unsubscribe(old)
        let note = try makeEvent()
        socket.deliver(.event(subscriptionID: "feed", note))
        var updates = new.makeAsyncIterator()
        #expect(await updates.next() == .event(note, relay: relayURL))
        #expect(harness.relay.session.withState { $0.requests["feed"] != nil })
    }
}
