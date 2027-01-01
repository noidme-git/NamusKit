import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import NamusKitWire
import Testing

/// Every operation of a relay and a pool that publishes, subscribes, presents credentials, takes a message in, makes
/// a decision or fails writes to the log it's given: at the level docs/KITS.md sets, under "nostr.relay" or
/// "nostr.pool", with URLs, keys, event and subscription IDs redacted, and never an event's content or the relay's
/// text.
///
/// The tests play the relays' servers, so they sit with the organisms. Contents, challenges and the relays' reasons
/// name "alice"; no message may show them. What no test can bring about is listed in ``LogCoverage/undriven``.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every relay and pool is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func token(_ url: URL) -> String { redactor.redact(url.absoluteString) }
    func token(_ event: Event) -> String { redactor.redact(event.id.hexEncodedString()) }
    func token(_ text: String) -> String { redactor.redact(text) }

    /// A relay whose credentials are waited for at connect, for `seconds`.
    static func challengedAtConnect(seconds: Int) -> Relay.Configuration {
        Relay.Configuration(
            connection: WebSocketConnection.Configuration(pingInterval: nil),
            challengeTimeout: .seconds(seconds)
        )
    }

    // MARK: Publishing

    @Test func aRelayLogsWhatComesOfEachPublish() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let accepted = try makeEvent("alice's first words")
        let publishing = Task { await harness.relay.publish(accepted) }
        _ = try await socket.nextClientMessage()
        socket.acknowledge(accepted)
        _ = await publishing.value

        let refused = try makeEvent("alice's second words")
        let refusing = Task { await harness.relay.publish(refused) }
        _ = try await socket.nextClientMessage()
        socket.deliver(.eventResult(eventID: refused.id, isAccepted: false, reason: RelayReason("blocked: alice")))
        _ = await refusing.value

        let unanswered = try makeEvent("alice's third words")
        let waiting = Task { await harness.relay.publish(unanswered) }
        _ = try await socket.nextClientMessage()
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        #expect(await waiting.value == .timedOut)

        await harness.relay.stop()
        let late = try makeEvent("alice's last words")
        #expect(await harness.relay.publish(late) == .failed(.stopped))

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Starting \(relay)")
        expectEntry(.info, "nostr.relay", "Event \(token(accepted)) accepted (no code) by \(relay)")
        expectEntry(.warning, "nostr.relay", "Event \(token(refused)) refused (blocked) by \(relay)")
        expectEntry(.warning, "nostr.relay", "Event \(token(unanswered)) timed out by \(relay)")
        expectEntry(.info, "nostr.relay", "Stopping \(relay)")
        expectEntry(
            .warning,
            "nostr.relay",
            "Didn't publish \(token(late)) to \(relay): the connection is closed (stopped)"
        )
        expectNothingPersonal(revealing: [accepted, refused, unanswered, late])
    }

    // MARK: Subscribing

    @Test func aRelayLogsItsSubscriptionsAndWhatComesOnThem() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        await #expect(throws: NostrError.invalidSubscriptionID) {
            try await harness.relay.subscribe(to: [Filter()], id: "")
        }
        // The first is kept until it's replaced: let go of, it would end, and there'd be nothing to replace.
        let replaced = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        let subscription = try await harness.relay.subscribe(to: [Filter(kinds: [.textNote])], id: "alice-inbox")
        withExtendedLifetime(replaced) {}
        _ = try await socket.nextClientMessage()
        _ = try await socket.nextClientMessage()
        let note = try makeEvent("alice's note")
        let other = try makeEvent("alice's reaction", kind: .reaction)
        socket.deliver(.event(subscriptionID: "alice-inbox", note))
        socket.deliver(.event(subscriptionID: "alice-inbox", note))
        socket.deliver(.event(subscriptionID: "alice-inbox", other))
        socket.deliver(.event(subscriptionID: "alice-elsewhere", note))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        socket.deliver(.notice("alice, welcome"))
        socket.deliver(.text(#"["NEG-MSG","alice-inbox","6100"]"#))
        socket.deliver(.text(#"["EVENT","alice"]"#))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(note, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await eventually { sink.entries.contains { $0.message.hasPrefix("Dropped a message from") } })

        let closing = try await harness.relay.subscribe(to: [Filter()], id: "alice-closing")
        _ = try await socket.nextClientMessage()
        socket.deliver(.closed(subscriptionID: "alice-closing", reason: RelayReason("restricted: alice")))
        var closingUpdates = closing.makeAsyncIterator()
        #expect(await closingUpdates.next() == .closed(RelayReason("restricted: alice"), relay: relayURL))
        await harness.relay.unsubscribe(subscription)
        await harness.relay.unsubscribe(subscription)

        let relay = token(relayURL)
        let inbox = token("alice-inbox")
        let elsewhere = token("alice-elsewhere")
        expectEntry(.warning, "nostr.relay", "Refused a subscription whose ID is empty or too long")
        expectEntry(.info, "nostr.relay", "Subscribing \(inbox) on \(relay), with 1 filter(s)")
        expectEntry(.debug, "nostr.relay", "Replaced the subscription \(inbox)")
        expectEntry(.debug, "nostr.relay", "Delivered \(token(note)) on \(inbox)")
        expectEntry(.debug, "nostr.relay", "Dropped a copy of \(token(note)) on \(inbox)")
        expectEntry(.warning, "nostr.relay", "Dropped an event from \(relay) that its filters don't match")
        expectEntry(.debug, "nostr.relay", "Dropped an event for \(elsewhere), which is closed")
        expectEntry(.debug, "nostr.relay", "\(inbox) reached the end of stored events")
        expectEntry(.debug, "nostr.relay", "\(relay) sent a notice")
        expectEntry(.debug, "nostr.relay", "Passed on a message from \(relay) of a kind this kit doesn't read")
        // The event its filters don't match was the socket's first message to fail its checks: the rest are counted.
        expectEntry(.debug, "nostr.relay", "Dropped a message from \(relay):")
        expectEntry(.warning, "nostr.relay", "\(relay) closed \(token("alice-closing")): restricted")
        expectEntry(.info, "nostr.relay", "Closing \(inbox) on \(relay)")
        expectEntry(.debug, "nostr.relay", "\(inbox) is closed already, or was replaced")
        expectNothingPersonal(revealing: [note, other])
    }

    @Test func aRelayLogsWhatItHoldsBackWhileItsConnectionIsDown() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.relay.waitUntil { state in
            if case .waitingToRetry = state { true } else { false }
        }
        await harness.relay.respond(toChallenge: "alice-challenge")
        // The login is signed asynchronously, then held back.
        #expect(await eventually { !entries(saying: "Held back AUTH").isEmpty })
        expectEntry(
            .debug,
            "nostr.relay",
            "Held back AUTH while waiting to retry: the next socket's setup sends what's still needed"
        )
        expectNothingPersonal()
    }

    @Test func aRelayLogsTheSubscriptionsItSendsASocketOnceItOpens() async throws {
        let harness = RelayHarness(log: log)
        let early = try await harness.relay.subscribe(to: [Filter()], id: "alice-early")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        // The socket holds its writes, so its setup is still restoring what it had when the next subscription comes.
        socket.setHoldsSends(true)
        socket.accept()
        _ = try await socket.nextHeldSend()
        let late = try await harness.relay.subscribe(to: [Filter()], id: "alice-late")
        socket.setHoldsSends(false)
        _ = try await socket.nextClientMessage()
        _ = try await socket.nextClientMessage()

        expectEntry(
            .debug,
            "nostr.relay",
            "Held back REQ while connecting: the next socket's setup sends what's still needed"
        )
        expectEntry(.debug, "nostr.relay", "Sending 1 subscription(s) made while the socket was set up")
        expectNothingPersonal()
        withExtendedLifetime((early, late)) {}
    }

    // MARK: Credentials

    @Test func aRelayLogsTheCredentialsItPresentsAndTheVerdicts() async throws {
        let harness = RelayHarness(credentials: [alice, bob], log: log)
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        let logins = try await readChallengeResponses(on: socket, challenge: "alice-challenge", keys: [alice, bob])
        let first = try #require(logins[alice.publicKey])
        let second = try #require(logins[bob.publicKey])
        socket.acknowledge(first)
        socket.deliver(.eventResult(eventID: second.id, isAccepted: false, reason: RelayReason("restricted: alice")))
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
        #expect(await eventually { sink.entries.contains { $0.message.contains("refused a credential") } })
        await harness.relay.setCredentials([RelayCredential(signer: LocalSigner(alice))])

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Presenting 2 credentials to \(relay)")
        expectEntry(.info, "nostr.relay", "\(relay) accepted \(token(alice.publicKey.hexEncodedString()))")
        expectEntry(.error, "nostr.relay", "\(relay) refused a credential: restricted")
        expectEntry(.notice, "nostr.relay", "Credentials for \(relay) changed: 1 key(s)")
        expectNothingPersonal(revealing: [first, second])
    }

    @Test func aChallengeWithNoCredentialsToPresentIsLogged() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        #expect(await eventually { !entries(saying: "sent a challenge").isEmpty })

        expectEntry(
            .debug,
            "nostr.relay",
            "\(token(relayURL)) sent a challenge, and there are no credentials to present"
        )
        #expect(socket.sentMessages.isEmpty)
        expectNothingPersonal()
    }

    @Test func aRefusalForWantOfCredentialsIsHeldAndLoggedWhenItEnds() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-all")
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: alice, log in")
        socket.deliver(.closed(subscriptionID: "alice-all", reason: refusal))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))

        let relay = token(relayURL)
        expectEntry(.debug, "nostr.relay", "Holding the refusal of \(token("alice-all")) until the credentials are")
        expectEntry(.warning, "nostr.relay", "\(relay) asked for credentials but sent no challenge")
        expectEntry(.warning, "nostr.relay", "\(relay) closed \(token("alice-all")): auth-required")
        expectNothingPersonal()
    }

    @Test func aHeldRefusalGoesAgainOnceACredentialIsAccepted() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-all")
        _ = try await socket.nextClientMessage()
        socket.deliver(.closed(subscriptionID: "alice-all", reason: RelayReason("auth-required: alice, log in")))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        socket.deliver(.challenge("alice-challenge"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "alice-all", filters: [Filter()]))

        expectEntry(.info, "nostr.relay", "Sending \(token("alice-all")) again, now a credential is accepted")
        expectNothingPersonal()
        withExtendedLifetime(subscription) {}
    }

    @Test func aNewSocketLogsItsChallengeItsVerdictsAndWhatItRestores() async throws {
        let harness = RelayHarness(credentials: [alice], configuration: Self.challengedAtConnect(seconds: 2), log: log)
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("alice-challenge"))
        socket.accept()
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice))
        _ = try await socket.nextClientMessage()
        await harness.relay.waitUntil { $0 == .open }

        let quiet = RelayHarness(credentials: [alice], configuration: Self.challengedAtConnect(seconds: 2), log: log)
        await quiet.relay.start()
        try await quiet.server.nextSocket().accept()
        #expect(await eventually { quiet.clock.pendingWaits.contains(.seconds(2)) })
        quiet.clock.advance(by: .seconds(2))
        await quiet.relay.waitUntil { $0 == .open }

        let chatty = RelayHarness(credentials: [alice], configuration: Self.challengedAtConnect(seconds: 2), log: log)
        await chatty.relay.start()
        let chattySocket = try await chatty.server.nextSocket()
        chattySocket.deliver(.notice("alice, hello"))
        chattySocket.accept()
        await chatty.relay.waitUntil { $0 == .open }

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(relay) on a new socket")
        expectEntry(.info, "nostr.relay", "\(relay) accepted \(token(alice.publicKey.hexEncodedString()))")
        expectEntry(
            .debug,
            "nostr.relay",
            "Restored 1 subscription(s) and sent 0 unanswered event(s) again on a new socket"
        )
        expectEntry(.debug, "nostr.relay", "No challenge came on a new socket within 2.0 seconds")
        expectEntry(.debug, "nostr.relay", "A new socket's first message wasn't a challenge: passing it on")
        expectNothingPersonal()
        withExtendedLifetime(subscription) {}
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// The entries whose message holds `fragment`, in the order they were written.
    func entries(saying fragment: String) -> [LogEntry] {
        sink.entries.filter { $0.message.contains(fragment) }
    }

    /// Expects the test to have logged, every entry to be under this kit's categories or its connections', and no
    /// message to show a URL, a key in any of its forms, a challenge, an event's ID or content, or the relays' text.
    func expectNothingPersonal(revealing events: [Event] = [], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let hidden = ["alice", "example.", "wss:"]
            + [alice, bob].flatMap { key in
                [key.publicKey.hexEncodedString(), key.publicKey.npub, Hex.encode(key.rawRepresentation), key.nsec]
            }
            + events.map { $0.id.hexEncodedString() }
        let categories = Set(LogCoverage.categories.values).union(LogCoverage.connectionCategories)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
