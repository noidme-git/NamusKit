import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitWire
import Testing

/// Every operation of a relay and a pool that publishes, subscribes, presents credentials, takes a message in, makes
/// a decision or fails writes to the log it's given: at the level docs/KITS.md sets, under "nostr.relay" or
/// "nostr.pool", with URLs, keys, event and subscription IDs redacted, and never an event's content or the relay's
/// text.
///
/// The tests play the relays' servers, so they sit with the organisms. Contents, challenges and the relays' reasons
/// name "alice"; no message may show them.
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
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(10)) }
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
        _ = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        let subscription = try await harness.relay.subscribe(to: [Filter(kinds: [.textNote])], id: "alice-inbox")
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
        socket.deliver(.text(#"["COUNT","alice-inbox",{"count":1}]"#))
        socket.deliver(.text(#"["EVENT","alice"]"#))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(note, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
        await waitUntil { sink.entries.contains { $0.message.hasPrefix("Dropped a message from") } }

        let closing = try await harness.relay.subscribe(to: [Filter()], id: "alice-closing")
        _ = try await socket.nextClientMessage()
        socket.deliver(.closed(subscriptionID: "alice-closing", reason: RelayReason("restricted: alice")))
        var closingUpdates = closing.makeAsyncIterator()
        #expect(await closingUpdates.next() == .closed(RelayReason("restricted: alice"), relay: relayURL))
        await harness.relay.unsubscribe(subscription)
        await harness.relay.unsubscribe(subscription)

        let relay = token(relayURL)
        let inbox = token("alice-inbox")
        expectEntry(.warning, "nostr.relay", "Refused a subscription whose ID is empty or too long")
        expectEntry(.info, "nostr.relay", "Subscribing \(inbox) on \(relay), with 1 filter(s)")
        expectEntry(.debug, "nostr.relay", "Replaced the subscription \(inbox)")
        expectEntry(.debug, "nostr.relay", "Delivered \(token(note)) on \(inbox)")
        expectEntry(.debug, "nostr.relay", "Dropped a copy of \(token(note)) on \(inbox)")
        expectEntry(.warning, "nostr.relay", "Dropped an event from \(relay) that its filters don't match")
        expectEntry(.debug, "nostr.relay", "Dropped an event for \(token("alice-elsewhere")), which is closed")
        expectEntry(.debug, "nostr.relay", "\(inbox) reached the end of stored events")
        expectEntry(.debug, "nostr.relay", "\(relay) sent a notice")
        expectEntry(.debug, "nostr.relay", "Ignored a message from \(relay) of a kind this kit doesn't read")
        expectEntry(.warning, "nostr.relay", "Dropped a message from \(relay):")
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
        expectEntry(.debug, "nostr.relay", "Held back AUTH while waiting to retry")
        expectNothingPersonal()
    }

    // MARK: Credentials

    @Test func aRelayLogsTheCredentialsItPresentsAndTheVerdicts() async throws {
        let harness = RelayHarness(credentials: [alice, bob], log: log)
        let socket = try await harness.open()
        socket.deliver(.challenge("alice-challenge"))
        let first = try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: alice)
        let second = try await readChallengeResponse(on: socket, challenge: "alice-challenge", key: bob)
        socket.acknowledge(first)
        socket.deliver(.eventResult(eventID: second.id, isAccepted: false, reason: RelayReason("restricted: alice")))
        await waitUntil { await harness.relay.acceptedKeys == [alice.publicKey] }
        await waitUntil { sink.entries.contains { $0.message.contains("refused a credential") } }
        await harness.relay.setCredentials([alice])

        let relay = token(relayURL)
        expectEntry(.info, "nostr.relay", "Presenting 2 credentials to \(relay)")
        expectEntry(.info, "nostr.relay", "\(relay) accepted \(token(alice.publicKey.hexEncodedString()))")
        expectEntry(.error, "nostr.relay", "\(relay) refused a credential: restricted")
        expectEntry(.notice, "nostr.relay", "Credentials for \(relay) changed: 1 key(s)")
        expectNothingPersonal(revealing: [first, second])
    }

    @Test func aRefusalForWantOfCredentialsIsHeldAndLoggedWhenItEnds() async throws {
        let harness = RelayHarness(credentials: [alice], log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-all")
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: alice, log in")
        socket.deliver(.closed(subscriptionID: "alice-all", reason: refusal))
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(10)) }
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
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(10)) }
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
        await waitUntil { quiet.clock.pendingWaits.contains(.seconds(2)) }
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
        expectEntry(.debug, "nostr.relay", "Restored 1 subscription(s) and sent 0 unanswered event(s) again")
        expectEntry(.debug, "nostr.relay", "No challenge came on a new socket within 2.0 seconds")
        expectEntry(.debug, "nostr.relay", "A new socket's first message wasn't a challenge: passing it on")
        expectNothingPersonal()
        withExtendedLifetime(subscription) {}
    }

    // MARK: The pool

    @Test func aPoolLogsItsRelaysItsPublishesAndItsSubscriptions() async throws {
        let first = RelayHarness(url: relayURL)
        let second = RelayHarness(url: otherRelayURL)
        let clock = ManualClock()
        let pool = RelayPool(relays: [first.relay, second.relay], clock: clock, log: log)
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in [first, second] {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }

        let event = try makeEvent("alice's words")
        let publishing = Task { await pool.publish(event) }
        for socket in sockets {
            _ = try await socket.nextClientMessage()
        }
        sockets[0].acknowledge(event)
        sockets[1].deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("blocked: alice")))
        _ = await publishing.value

        let refused = try makeEvent("alice's refused words")
        let refusing = Task { await pool.publish(refused) }
        for socket in sockets {
            _ = try await socket.nextClientMessage()
            socket.deliver(.eventResult(eventID: refused.id, isAccepted: false, reason: RelayReason("blocked: alice")))
        }
        _ = await refusing.value
        _ = await pool.publish(event, to: [URL(string: "wss://alice.example.net")!])

        await #expect(throws: NostrError.invalidSubscriptionID) { try await pool.subscribe(to: [Filter()], id: "") }
        let subscription = try await pool.subscribe(to: [Filter()], id: "alice-merged")
        _ = try await pool.subscribe(to: [Filter()], on: [], id: "alice-nowhere")
        for socket in sockets {
            _ = try await socket.nextClientMessage()
            socket.deliver(.event(subscriptionID: "alice-merged", event))
        }
        sockets[0].deliver(.endOfStoredEvents(subscriptionID: "alice-merged"))
        await waitUntil { sink.entries.contains { $0.message.hasPrefix("Dropped a copy of an event") } }
        await waitUntil { clock.pendingWaits.contains(.seconds(10)) }
        clock.advance(by: .seconds(10))
        await waitUntil { sink.entries.contains { $0.message.hasPrefix("Not every relay") } }
        let replaced = try await pool.subscribe(to: [Filter()], id: "alice-merged")
        await pool.unsubscribe(subscription)
        await pool.unsubscribe(replaced)

        let third = RelayHarness(url: URL(string: "wss://alice.example.net")!)
        await pool.add(third.relay)
        await pool.add(third.relay)
        await pool.remove(third.relay.url)
        await pool.remove(third.relay.url)
        await pool.stop()

        let category = "nostr.pool"
        let merged = token("alice-merged")
        let net = token(third.relay.url)
        expectEntry(.info, category, "Starting 2 relay(s)")
        expectEntry(.info, category, "Event \(token(event)) accepted by 1 of 2 relay(s)")
        expectEntry(.error, category, "Event \(token(refused)) accepted by none of 2 relay(s)")
        expectEntry(.warning, category, "Published \(token(event)) to no relay: none was chosen")
        expectEntry(.warning, category, "Refused a subscription whose ID is empty or too long")
        expectEntry(.info, category, "Subscribing \(merged) on 2 relay(s), with 1 filter(s)")
        expectEntry(.warning, category, "Subscribed \(token("alice-nowhere")) on no relay: it ends at once")
        expectEntry(.debug, category, "Dropped a copy of an event another relay delivered")
        expectEntry(.notice, category, "Not every relay sent the end of stored events within 10.0 seconds")
        expectEntry(.debug, category, "Replaced the merged subscription \(merged)")
        expectEntry(.debug, category, "\(merged) is closed already, or was replaced")
        expectEntry(.info, category, "Unsubscribing \(merged)")
        expectEntry(.notice, category, "Added the relay \(net)")
        expectEntry(.notice, category, "Replaced the relay \(net)")
        expectEntry(.notice, category, "Removed the relay \(net)")
        expectEntry(.debug, category, "No relay \(net) to remove")
        expectEntry(.info, category, "Stopping 2 relay(s)")
        expectNothingPersonal(revealing: [event, refused])
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitNostr")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /nostr(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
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

    /// Expects the test to have logged, every entry to be under this kit's categories or its connections', and no
    /// message to show a URL, a key, a challenge, an event's ID or content, or the relays' text.
    func expectNothingPersonal(revealing events: [Event] = [], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let hidden = ["alice", "example.", "wss:"]
            + [alice, bob].flatMap { [$0.publicKey.hexEncodedString(), Hex.encode($0.rawRepresentation)] }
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

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Relay": "nostr.relay",
        "RelayPool": "nostr.pool"
    ]

    /// The categories a relay's connection writes under, NamusKitRealtime's own.
    static let connectionCategories: Set<String> = ["realtime", "realtime.opening", "realtime.heartbeat"]

    /// The public types that don't log, and why. Signing, verifying, sealing and wrapping are methods on these
    /// values: pure cryptography and encoding, which throw what went wrong for their callers to log.
    static let silentTypes: [String: String] = [
        "ClientMessage": "A value: a message to a relay, encoded and parsed without side effects.",
        "RelayMessage": "A value: a message from a relay; the relay logs what it does with each.",
        "Event": "A value: a signed event, which verifies itself.",
        "UnsignedEvent": "A value: an event before it's signed.",
        "Filter": "A value: which events a subscription asks for, and its matching.",
        "Subscription": "A stream of updates; the relay and the pool log what they put in it.",
        "SubscriptionUpdate": "A value: one update on a subscription.",
        "PublishOutcome": "A value: what came of a publish, which the relay and the pool log by its code.",
        "RelayReason": "A value: a relay's code and text; logs carry only the code.",
        "NostrError": "A value: the error this kit throws, which the relay and the pool log as they throw it.",
        "PrivateKey": "A value: a secret key, which signs and never shows itself.",
        "PublicKey": "A value: a public key.",
        "SchnorrSignature": "A value.",
        "ConversationKey": "A value: an encryption key between two people, which seals and opens.",
        "GiftWrapping": "Pure cryptography: seals and opens gift wraps, throwing what went wrong for its caller to log."
    ]

    /// Branches that log but that no test here brings about: signing a challenge's response fails only with a broken
    /// key, and a held refusal is forgotten or sent again on its socket only as the credential tests drive it, which
    /// run without a log; a merged subscription's and a relay's reader falling behind are driven by the queue tests.
    static let undriven = [
        "nostr.relay: Couldn't sign a response to <relay>'s challenge with any credential",
        "nostr.relay: Forgot the refusal of <id> from an earlier socket",
        "nostr.relay: Publishing <id> again, now a credential is accepted",
        "nostr.relay: Ignored a verdict on <id>, which isn't being published",
        "nostr.relay: Holding the refusal of <event> until the credentials are settled",
        "nostr.relay: No CLOSE to send for <id>: the connection is closed",
        "nostr.relay: <relay> gave no verdict on <count> credentials",
        "nostr.relay: Event <id> failed (cancelled): its task was cancelled",
        "nostr.relay: A subscription's reader fell behind; dropping its oldest updates",
        "nostr.pool: A merged subscription's reader fell behind; dropping its oldest updates"
    ]
}
