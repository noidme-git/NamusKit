import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay logs at its edges: answers it didn't wait for, a publish called off, credentials it got no verdict on,
/// refusals it held, a reader that falls behind, and messages that fail their checks again and again.
extension LogCoverageTests {
    // MARK: Publishing

    @Test func aVerdictOnNoPublishAndACloseWithNoConnectionAreLogged() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let stray = try makeEvent("alice's stray words")
        socket.deliver(.eventResult(eventID: stray.id, isAccepted: true, reason: RelayReason("")))
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        _ = try await socket.nextClientMessage()
        #expect(await eventually { sink.entries.contains { $0.message.hasPrefix("Ignored a verdict on") } })
        await harness.relay.stop()
        await harness.relay.unsubscribe(subscription)

        expectEntry(.debug, "nostr.relay", "Ignored a verdict on \(token(stray)), which isn't being published")
        expectEntry(.debug, "nostr.relay", "No CLOSE to send for \(token("alice-inbox")): the connection is closed")
        expectNothingPersonal(revealing: [stray])
    }

    @Test func aPublishWhoseTaskIsCancelledIsLoggedAtDebug() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let event = try makeEvent("alice's words")
        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        publishing.cancel()
        #expect(await publishing.value == .failed(.cancelled))

        expectEntry(.debug, "nostr.relay", "Event \(token(event)) failed (cancelled): its task was cancelled")
        expectNothingPersonal(revealing: [event])
    }

    // MARK: Subscribing

    @Test func endsAndClosingsForSubscriptionsThatAreClosedAreIgnored() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        _ = try await socket.nextClientMessage()
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-elsewhere"))
        socket.deliver(.closed(subscriptionID: "alice-elsewhere", reason: RelayReason("error: alice")))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await eventually { !entries(saying: "Ignored the relay closing").isEmpty })

        let inbox = token("alice-inbox")
        let elsewhere = token("alice-elsewhere")
        expectEntry(.debug, "nostr.relay", "Ignored an end of stored events for \(inbox): it's closed, or had its end")
        expectEntry(.debug, "nostr.relay", "Ignored an end of stored events for \(elsewhere): it's closed, or had its")
        expectEntry(.debug, "nostr.relay", "Ignored the relay closing \(elsewhere), which is closed already")
        expectNothingPersonal()
    }

    // MARK: Credentials

    @Test func aRelayThatGivesNoVerdictOnTheCredentialsIsLogged() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        _ = try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice)
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        #expect(await eventually { sink.entries.contains { $0.message.contains("gave no verdict") } })

        expectEntry(.warning, "nostr.relay", "\(token(relayURL)) gave no verdict on 1 credentials")
        expectNothingPersonal()
    }

    @Test func anEventRefusedForWantOfCredentialsIsHeldThenPublishedAgain() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        let event = try makeEvent("alice's words")
        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("auth-required: alice")))
        socket.deliver(.challenge("alice-challenge"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice))
        #expect(try await socket.nextClientMessage() == .event(event))
        socket.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))

        expectEntry(.debug, "nostr.relay", "Holding the refusal of \(token(event)) until the credentials are settled")
        expectEntry(.info, "nostr.relay", "Publishing \(token(event)) again, now a credential is accepted")
        expectNothingPersonal(revealing: [event])
    }

    @Test func refusalsHeldOnAnEarlierSocketAreForgottenOnceTheNextAcceptsAKey() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-all")
        _ = try await socket.nextClientMessage()
        let event = try makeEvent("alice's words")
        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: alice")
        socket.deliver(.closed(subscriptionID: "alice-all", reason: refusal))
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: refusal))
        #expect(await eventually { await harness.relay.isHoldingRefusal(of: "alice-all") })
        #expect(await eventually { !entries(saying: "Holding the refusal of \(token(event))").isEmpty })

        // The next socket restores the subscription and sends the event again; its relay challenges, and accepts.
        let next = try await harness.reconnect(after: socket)
        let firstRestored = try await next.nextClientMessage()
        let secondRestored = try await next.nextClientMessage()
        let restored = [firstRestored, secondRestored]
        #expect(restored.contains(.request(subscriptionID: "alice-all", filters: [Filter()])))
        #expect(restored.contains(.event(event)))
        next.deliver(.challenge("alice-challenge"))
        next.acknowledge(try await readChallengeResponse(on: next, challenge: "alice-challenge", key: alice))
        #expect(await eventually { !entries(saying: "Forgot the refusal of \(token(event))").isEmpty })
        next.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))

        expectEntry(.debug, "nostr.relay", "Forgot the refusal of \(token("alice-all")) from an earlier socket")
        expectEntry(.debug, "nostr.relay", "Forgot the refusal of \(token(event)) from an earlier socket")
        expectNothingPersonal(revealing: [event])
        withExtendedLifetime(subscription) {}
    }

    // MARK: Readers and relays that fall behind or misbehave

    @Test func aSubscriptionsReaderThatFallsBehindIsLoggedOnceUntilItCatchesUp() async throws {
        var configuration = Relay.Configuration.testing
        configuration.updateQueueCapacity = 2
        let harness = RelayHarness(configuration: configuration, log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-all")
        let probe = try await harness.relay.subscribe(to: [Filter()], id: "alice-probe")
        _ = try await socket.nextClientMessage()
        _ = try await socket.nextClientMessage()
        let events = try (1...5).map { try makeEvent("alice's words \($0)") }
        for event in events.prefix(4) {
            socket.deliver(.event(subscriptionID: "alice-all", event))
        }
        // The relay takes its socket's messages in order: once the probe's end comes, the four events are in.
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-probe"))
        var probeUpdates = probe.makeAsyncIterator()
        #expect(await probeUpdates.next() == .endOfStoredEvents)
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(events[2], relay: relayURL))
        #expect(await updates.next() == .event(events[3], relay: relayURL))
        socket.deliver(.event(subscriptionID: "alice-all", events[4]))
        #expect(await updates.next() == .event(events[4], relay: relayURL))
        #expect(await eventually { !entries(saying: "fell behind and lost").isEmpty })

        expectEntry(.warning, "nostr.relay", "A subscription's reader fell behind; dropping its oldest updates")
        expectEntry(.warning, "nostr.relay", "A subscription's reader fell behind and lost 2 updates")
        #expect(entries(saying: "dropping its oldest updates").count == 1)
        expectNothingPersonal(revealing: events)
    }

    @Test func aRelaysMessagesThatFailTheirChecksAreAWarningOncePerSocket() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        for _ in 0 ..< 3 {
            socket.deliver(.text(#"["EVENT","alice"]"#))
        }
        #expect(await eventually { entries(saying: "Dropped a message from").count == 3 })
        let next = try await harness.reconnect(after: socket)
        next.deliver(.notice("alice, hello"))
        #expect(await eventually { !entries(saying: "that failed their checks").isEmpty })

        // On the next socket, the count starts again, and stopping writes its report.
        next.deliver(.text(#"["EVENT","alice"]"#))
        next.deliver(.text(#"["EVENT","alice"]"#))
        #expect(await eventually { entries(saying: "Dropped a message from").count == 5 })
        await harness.relay.stop()

        let relay = token(relayURL)
        #expect(entries(saying: "Dropped a message from \(relay):").map(\.level) == [
            .warning, .debug, .debug, .warning, .debug
        ])
        expectEntry(.warning, "nostr.relay", "Dropped 2 more message(s) from \(relay) that failed their checks")
        expectEntry(.warning, "nostr.relay", "Dropped 1 more message(s) from \(relay) that failed their checks")
        expectNothingPersonal()
    }

    @Test func aSocketThatEndsReportsWhatFailedItsChecksWithoutWaitingForTheNext() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        for _ in 0 ..< 3 {
            socket.deliver(.text(#"["EVENT","alice"]"#))
        }
        #expect(await eventually { entries(saying: "Dropped a message from").count == 3 })
        // The socket drops, and no next one opens: the clock never reaches the retry.
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        #expect(await eventually { !entries(saying: "that failed their checks").isEmpty })

        let relay = token(relayURL)
        expectEntry(.warning, "nostr.relay", "Dropped 2 more message(s) from \(relay) that failed their checks")
        #expect(harness.server.sockets.count == 1)
        expectNothingPersonal()
    }

    @Test func aConnectionThatClosesForGoodReportsWhatFailedItsChecks() async throws {
        let configuration = Relay.Configuration(
            connection: WebSocketConnection.Configuration(pingInterval: nil, nonRetryableCloseCodes: [4001])
        )
        let harness = RelayHarness(configuration: configuration, log: log)
        let socket = try await harness.open()
        for _ in 0 ..< 2 {
            socket.deliver(.text(#"["EVENT","alice"]"#))
        }
        #expect(await eventually { entries(saying: "Dropped a message from").count == 2 })
        socket.fail(with: .closedByServer(code: 4001, reason: "alice, goodbye"))
        await harness.relay.waitUntil { state in
            if case .closed = state { true } else { false }
        }
        #expect(await eventually { !entries(saying: "that failed their checks").isEmpty })

        let relay = token(relayURL)
        expectEntry(.warning, "nostr.relay", "Dropped 1 more message(s) from \(relay) that failed their checks")
        expectNothingPersonal()
    }
}
