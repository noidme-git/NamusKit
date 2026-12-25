import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Relays on scripted servers in one pool, which keeps their health on its own clock: what the pool records of each
/// relay's answers and connections, which relays its writes leave out and its reads don't wait for, and when a pause
/// ends.
@Suite(.timeLimit(.minutes(1)))
struct PoolHealthTests {
    /// A pool of a relay at each of `urls`, keeping its relays' health with `exempt` exempt, on its clock.
    struct Harness {
        let relays: [RelayHarness]
        let clock = ManualClock()
        let pool: RelayPool
        let health: RelayHealth

        init(_ urls: [URL] = [relayURL, otherRelayURL], exempt: Set<URL> = []) throws {
            relays = urls.map { RelayHarness(url: $0) }
            pool = RelayPool(
                relays: relays.map(\.relay), health: RelayHealthPolicy(exempt: exempt), clock: clock, now: { fixedNow }
            )
            health = try #require(pool.health)
        }

        /// Starts the pool, and returns each relay's socket once each is open.
        func open() async throws -> [ScriptedSocket] {
            await pool.start()
            var sockets: [ScriptedSocket] = []
            for harness in relays {
                let socket = try await harness.server.nextSocket()
                socket.accept()
                await harness.relay.waitUntil { $0 == .open }
                sockets.append(socket)
            }
            return sockets
        }

        /// The relay at `url`'s health now.
        func state(of url: URL = relayURL) async -> RelayHealth.State {
            await health.state(of: url)
        }
    }

    static let needsFirst = PublishPlan(acceptance: .these([relayURL]))

    /// Publishes a new event under `plan`, each socket answering it with its answer: `nil` when the event isn't
    /// expected there.
    func publish(
        under plan: PublishPlan = PublishPlan(),
        in harness: Harness,
        on sockets: [ScriptedSocket],
        answers: [String?]
    ) async throws -> PublishResult {
        let event = try makeEvent(UUID().uuidString)
        let publishing = Task { await harness.pool.publish(event, plan: plan) }
        for (socket, answer) in zip(sockets, answers) {
            guard let answer else { continue }
            #expect(try await socket.nextClientMessage() == .event(event))
            let isAccepted = answer.isEmpty || answer.hasPrefix("duplicate:")
            socket.deliver(.eventResult(eventID: event.id, isAccepted: isAccepted, reason: RelayReason(answer)))
        }
        return await publishing.value
    }

    /// Rests the first relay with three `error:` answers in a row, the other relays accepting.
    func restFirstRelay(in harness: Harness, on sockets: [ScriptedSocket]) async throws {
        for _ in 0..<3 {
            let others = Array(repeating: "", count: sockets.count - 1)
            _ = try await publish(in: harness, on: sockets, answers: ["error: the disk is full"] + others)
        }
        #expect(await harness.state().restingUntil == fixedNow.addingTimeInterval(60))
    }

    // MARK: Writes

    @Test func aRelayThatFailsThreeWritesInARowRestsAndWritesThatDontNeedItLeaveItOut() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await restFirstRelay(in: harness, on: sockets)

        let result = try await publish(in: harness, on: sockets, answers: [nil, ""])

        #expect(result.verdict == .accepted)
        #expect(Set(result.outcomes.keys) == [otherRelayURL])
        #expect(result.deferred == [relayURL: .resting(wait: .seconds(60))])
    }

    @Test func aWriteThatNeedsARestingRelayStillGoesToIt() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await restFirstRelay(in: harness, on: sockets)

        let result = try await publish(under: Self.needsFirst, in: harness, on: sockets, answers: ["", ""])

        #expect(result.verdict == .accepted)
        #expect(await harness.state().isHealthy)
    }

    @Test func aWriteWithNoOtherRelayToGoToStillGoesToARestingOne() async throws {
        let harness = try Harness([relayURL])
        let sockets = try await harness.open()
        try await restFirstRelay(in: harness, on: sockets)

        let result = try await publish(in: harness, on: sockets, answers: [""])

        #expect(result.verdict == .accepted)
    }

    @Test func aFinalRefusalPausesWritesToTheRelayWhileReadsGoOn() async throws {
        let harness = try Harness([relayURL])
        let sockets = try await harness.open()
        let refused = try await publish(under: Self.needsFirst, in: harness, on: sockets, answers: ["blocked: no"])
        #expect(refused.verdict == .refused(RelayReason("blocked: no")))
        #expect(await harness.state().writesPausedUntil == fixedNow.addingTimeInterval(900))

        let deferred = try await publish(under: Self.needsFirst, in: harness, on: sockets, answers: [nil])
        #expect(deferred.verdict == .retry(after: nil))
        #expect(deferred.outcomes.isEmpty)
        #expect(deferred.deferred == [relayURL: .writesPaused(wait: .seconds(900))])
        #expect(deferred.rateLimit == .paused(retryAfter: .seconds(900)))

        let subscription = try await harness.pool.subscribe(to: [Filter(kinds: [.textNote])], id: "notes")
        let request = ClientMessage.request(subscriptionID: "notes", filters: [Filter(kinds: [.textNote])])
        #expect(try await sockets[0].nextClientMessage() == request)
        await harness.pool.unsubscribe(subscription)
    }

    @Test func aRateLimitPausesWritesThatDontNeedTheRelay() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        _ = try await publish(in: harness, on: sockets, answers: ["rate-limited: slow down", ""])
        #expect(await harness.state().writesPausedUntil == fixedNow.addingTimeInterval(60))

        let result = try await publish(in: harness, on: sockets, answers: [nil, ""])

        #expect(Set(result.outcomes.keys) == [otherRelayURL])
        #expect(result.deferred == [relayURL: .writesPaused(wait: .seconds(60))])
    }

    @Test func aHeldAnswerPausesNothing() async throws {
        let harness = try Harness([relayURL])
        let sockets = try await harness.open()
        var plan = Self.needsFirst
        plan.heldAnswer = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

        let result = try await publish(under: plan, in: harness, on: sockets, answers: ["restricted: held for review"])

        #expect(result.verdict == .held(RelayReason("restricted: held for review")))
        #expect(await harness.state().isHealthy)
    }

    @Test func anExemptRelayIsWrittenToWhateverItAnswers() async throws {
        let harness = try Harness([relayURL], exempt: [relayURL])
        let sockets = try await harness.open()
        _ = try await publish(under: Self.needsFirst, in: harness, on: sockets, answers: ["blocked: no"])
        for _ in 0..<3 {
            _ = try await publish(in: harness, on: sockets, answers: ["error: the disk is full"])
        }
        #expect(await harness.state().isHealthy)

        let result = try await publish(under: Self.needsFirst, in: harness, on: sockets, answers: [""])

        #expect(result.verdict == .accepted)
    }

    // MARK: The pool's clock

    @Test func aPoolsOwnHealthEndsAPauseOnThePoolsClock() async throws {
        let harness = try Harness([relayURL])
        let sockets = try await harness.open()
        _ = try await publish(in: harness, on: sockets, answers: ["rate-limited: slow down"])
        #expect(await harness.pool.relaysTakingEvents().isEmpty)

        harness.clock.advance(by: .seconds(60))

        #expect(await harness.pool.relaysTakingEvents() == [relayURL])
    }

    // MARK: Reads

    @Test func aSubscriptionHearsARelayThatRestedWhenItBeganOnceItAnswers() async throws {
        let harness = try Harness()
        let sockets = try await harness.open()
        try await restFirstRelay(in: harness, on: sockets)
        let notes = [Filter(kinds: [.textNote])]
        let subscription = try await harness.pool.subscribe(to: notes, id: "notes")
        _ = try await sockets[1].nextClientMessage()
        sockets[1].deliver(.endOfStoredEvents(subscriptionID: "notes"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)

        #expect(try await sockets[0].nextClientMessage() == .request(subscriptionID: "notes", filters: notes))
        let late = try makeEvent("late")
        sockets[0].deliver(.event(subscriptionID: "notes", late))

        #expect(await updates.next() == .event(late, relay: relayURL))
        await harness.pool.unsubscribe(subscription)
    }

    // MARK: Connections

    /// Fails the relay's next attempt to connect with `error`, and returns once the relay has moved on from it.
    func failNextAttempt(of harness: RelayHarness, with error: RealtimeError) async throws {
        try await harness.server.nextSocket().fail(with: error)
        await harness.relay.waitUntil { state in
            switch state {
            case .waitingToRetry, .closed: true
            case .connecting, .open, .waitingForNetwork: false
            }
        }
    }

    /// Lets the relay waiting to retry try again.
    func retry(_ harness: RelayHarness) async {
        #expect(await eventually { harness.clock.sleeperCount > 0 })
        harness.clock.advance(by: .seconds(60))
    }

    @Test func aRelayWhoseConnectionFailsThreeTimesRestsUntilOneOpens() async throws {
        let harness = try Harness([relayURL])
        let relay = harness.relays[0]
        await harness.pool.start()
        for attempt in 1...3 {
            try await failNextAttempt(of: relay, with: .connectionFailed(.cannotConnectToHost))
            if attempt < 3 {
                await retry(relay)
            }
        }
        #expect(await eventually { await harness.state().restingUntil != nil })
        #expect(await harness.state().restingUntil == fixedNow.addingTimeInterval(60))

        await retry(relay)
        try await relay.server.nextSocket().accept()

        #expect(await eventually { await harness.state().isHealthy })
    }

    @Test func aServerThatAnswersButNotAsARelayRestsSixHours() async throws {
        let harness = try Harness([relayURL])
        await harness.pool.start()

        try await failNextAttempt(of: harness.relays[0], with: .handshakeRejected(statusCode: 404, retryAfter: nil))

        #expect(await eventually { await harness.state().restingUntil != nil })
        #expect(await harness.state().restingUntil == fixedNow.addingTimeInterval(21_600))
    }
}
