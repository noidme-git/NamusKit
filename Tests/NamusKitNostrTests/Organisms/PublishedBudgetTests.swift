import Foundation
@testable import NamusKitAPI
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A relay's own count of the writes it lets one sender make, as the write bucket it publishes says: it takes a write
/// while it has one, refuses the rest as too many, and refills by its rate, never above its burst.
struct PublishedBucket {
    let burst: Double
    let refillPerSecond: Double
    private(set) var writes: Double

    init(burst: Int, refillPerSecond: Double) {
        self.burst = Double(burst)
        self.refillPerSecond = refillPerSecond
        writes = Double(burst)
    }

    /// Refills the bucket for `seconds`.
    mutating func pass(seconds: Double) {
        writes = min(burst, writes + seconds * refillPerSecond)
    }

    /// Takes a write, and returns whether there was one.
    mutating func takeWrite() -> Bool {
        guard writes >= 1 - 1e-9 else { return false }
        writes -= 1
        return true
    }
}

/// How a pool paces its writes to each relay (CL4 and AR5): at its plan's priority, and no faster than the write
/// buckets the relay publishes, the stricter of its network's and one key's, or as the relay's own pacing when it
/// publishes none, or looser ones.
@Suite(.timeLimit(.minutes(1)))
struct PublishedBudgetTests {
    /// A relay information document whose limitation publishes `buckets`, a JSON object's members.
    static func publishing(_ buckets: String) -> String {
        #"{"limitation":{"write_buckets":{\#(buckets)}}}"#
    }

    /// Publishes `count` events named `name` under `plan`, each in its own task, and returns the tasks.
    func publish(
        _ count: Int,
        named name: String = "bulk",
        under plan: PublishPlan,
        to pool: RelayPool
    ) throws -> [Task<PublishResult, Never>] {
        try (0..<count).map { index in
            let event = try makeEvent("\(name) \(index)")
            return Task { await pool.publish(event, plan: plan) }
        }
    }

    /// The events sent on `socket` so far, in order.
    func sentEvents(on socket: ScriptedSocket) throws -> [Event] {
        try socket.sentMessages.compactMap { message in
            guard case .text(let text) = message, case .event(let event) = try ClientMessage(parsing: text) else {
                return nil
            }
            return event
        }
    }

    /// Answers the next `count` events `relay` sends on `socket` as `bucket`, the relay's own count, lets them through,
    /// and returns once `relay` has taken every answer: each publish has ended then, its timeout with it, so the clock
    /// can move on.
    func answer(
        _ count: Int,
        from relay: Relay,
        on socket: ScriptedSocket,
        as bucket: inout PublishedBucket
    ) async throws {
        var answered: [Event.ID] = []
        for _ in 0..<count {
            guard case .event(let event) = try await socket.nextClientMessage() else {
                Issue.record("Expected an event")
                return
            }
            let isAccepted = bucket.takeWrite()
            let reason = RelayReason(isAccepted ? "" : "rate-limited: slow down")
            socket.deliver(.eventResult(eventID: event.id, isAccepted: isAccepted, reason: reason))
            answered.append(event.id)
        }
        for id in answered {
            #expect(await eventually { await relay.isPublishing(id) == false })
        }
    }

    /// Returns once `clock` has a write waiting for its budget to refill, a wait shorter than a publish's timeout, or
    /// once `socket` has been sent more than `count` messages, as it shouldn't.
    func waitForAPacedWrite(on clock: ManualClock, orMoreThan count: Int, on socket: ScriptedSocket) async {
        #expect(await eventually {
            clock.pendingWaits.contains { $0 < .seconds(10) } || socket.sentMessages.count > count
        })
    }

    // MARK: Published buckets

    @Test func aPublishedKeyBucketPacesABulkOfTwentyFiveWithNoRefusal() async throws {
        let informed = try InformedRelay(Self.publishing(#""key":{"burst":20,"refill_per_second":0.2}"#))
        let harness = PlanHarness([informed.url], information: informed.fetcher)
        let socket = try #require(try await harness.open().first)
        #expect(await harness.pool.information(for: informed.url)?.limits.writesPerKey?.burst == 20)
        let relay = harness.relays[0].relay
        let clock = harness.relays[0].clock
        var bucket = PublishedBucket(burst: 20, refillPerSecond: 0.2)

        let publishing = try publish(25, under: PublishPlan(priority: .low), to: harness.pool)

        // Low writes leave the last 10 of the 20 for others, then go one every 5 seconds as the bucket refills.
        #expect(await eventually { socket.sentMessages.count >= 10 })
        try await answer(10, from: relay, on: socket, as: &bucket)
        for sent in 11...25 {
            #expect(await eventually {
                clock.pendingWaits.contains(.seconds(5)) || socket.sentMessages.count >= sent
            })
            #expect(socket.sentMessages.count == sent - 1)
            clock.advance(by: .seconds(5))
            bucket.pass(seconds: 5)
            try await answer(1, from: relay, on: socket, as: &bucket)
        }
        for task in publishing {
            #expect(await task.cancellableValue.verdict == .accepted)
        }
    }

    @Test func limitsLandingInTheMiddleOfABulkPaceItsRestWithNoRefusal() async throws {
        // The relay's information comes only once the test moves its server's clock on: after the bulk has begun.
        let serverClock = ManualClock()
        let document = Self.publishing(#""key":{"burst":20,"refill_per_second":0.2}"#)
        let server = StubServer(clock: serverClock) { _ in
            .text(document, headers: ["Content-Type": "application/nostr+json"]).delayed(by: .seconds(1))
        }
        let url = try #require(URL(string: "wss://\(server.host)/"))
        let fetcher = RelayInformationFetcher(route: server.makeRoute(), clock: ManualClock(), now: { fixedNow })
        let harness = PlanHarness([url], information: fetcher)
        let socket = try #require(try await harness.open().first)
        let relay = harness.relays[0].relay
        let clock = harness.relays[0].clock
        var bucket = PublishedBucket(burst: 20, refillPerSecond: 0.2)

        // Until then the relay's own pacing lets low writes take 20 of its 30 at once, leaving the last 10 for more
        // urgent ones, and the relay's bucket of 20 takes them all.
        let publishing = try publish(25, under: PublishPlan(priority: .low), to: harness.pool)
        #expect(await eventually { socket.sentMessages.count >= 20 })
        try await answer(20, from: relay, on: socket, as: &bucket)
        #expect(await eventually {
            clock.pendingWaits.contains(where: RelayPacingTests.isOneRefill) || socket.sentMessages.count > 20
        })
        #expect(socket.sentMessages.count == 20)

        // The limits land. The 20 writes spent stay spent, so the 5 waiting go at the relay's pace: once its bucket
        // has refilled past the last 10, the first after 55 seconds, then one every 5 seconds.
        await serverClock.waitForSleepers(count: 1)
        serverClock.advance(by: .seconds(1))
        #expect(await harness.pool.information(for: url)?.limits.writesPerKey?.burst == 20)
        clock.advance(by: .seconds(1))
        bucket.pass(seconds: 1)
        #expect(await eventually { clock.pendingWaits.contains(.seconds(54)) || socket.sentMessages.count > 20 })
        #expect(socket.sentMessages.count == 20)
        clock.advance(by: .seconds(54))
        bucket.pass(seconds: 54)
        try await answer(1, from: relay, on: socket, as: &bucket)
        for sent in 22...25 {
            #expect(await eventually {
                clock.pendingWaits.contains(.seconds(5)) || socket.sentMessages.count >= sent
            })
            #expect(socket.sentMessages.count == sent - 1)
            clock.advance(by: .seconds(5))
            bucket.pass(seconds: 5)
            try await answer(1, from: relay, on: socket, as: &bucket)
        }
        for task in publishing {
            #expect(await task.cancellableValue.verdict == .accepted)
        }
    }

    @Test func theStricterOfTheNetworksAndTheKeysBucketsPacesTheRelay() async throws {
        let informed = try InformedRelay(Self.publishing(#"""
            "network":{"burst":10,"refill_per_second":2},"key":{"burst":20,"refill_per_second":0.5}
            """#))
        let harness = PlanHarness([informed.url], information: informed.fetcher)
        let socket = try #require(try await harness.open().first)
        _ = await harness.pool.information(for: informed.url)

        // The network's burst of 10, then the key's refill: one write every 2 seconds.
        _ = try publish(11, under: PublishPlan(priority: .high), to: harness.pool)

        #expect(await eventually { socket.sentMessages.count >= 10 })
        #expect(await eventually {
            harness.relays[0].clock.pendingWaits.contains(.seconds(2)) || socket.sentMessages.count > 10
        })
        #expect(harness.relays[0].clock.pendingWaits.contains(.seconds(2)))
        #expect(socket.sentMessages.count == 10)
        await harness.pool.stop()
    }

    @Test(arguments: [
        #"{"limitation":{}}"#,
        publishing(#""network":{"burst":60,"refill_per_second":3},"key":{"burst":50,"refill_per_second":2}"#)
    ])
    func aRelayPublishingNoStricterBucketIsPacedAsItsOwnPacingSays(document: String) async throws {
        let informed = try InformedRelay(document)
        let harness = PlanHarness([informed.url], information: informed.fetcher)
        let socket = try #require(try await harness.open().first)
        _ = await harness.pool.information(for: informed.url)

        // The default: 30 at once, then one every two thirds of a second.
        _ = try publish(31, under: PublishPlan(priority: .high), to: harness.pool)

        #expect(await eventually { socket.sentMessages.count >= 30 })
        #expect(await eventually {
            harness.relays[0].clock.pendingWaits.contains(where: RelayPacingTests.isOneRefill)
                || socket.sentMessages.count > 30
        })
        #expect(harness.relays[0].clock.pendingWaits.contains(where: RelayPacingTests.isOneRefill))
        #expect(socket.sentMessages.count == 30)
        await harness.pool.stop()
    }

    @Test func aBucketSlowerThanOneWriteAMinuteCountsAsOneAMinute() async throws {
        // A relay isn't trusted: one write a day would hold every publish to it for a day.
        let informed = try InformedRelay(Self.publishing(#""key":{"burst":1,"refill_per_second":0.0000116}"#))
        let harness = PlanHarness([informed.url], information: informed.fetcher)
        let socket = try #require(try await harness.open().first)
        _ = await harness.pool.information(for: informed.url)

        _ = try publish(2, under: PublishPlan(priority: .high), to: harness.pool)

        // The second write waits a minute for its refill.
        let clock = harness.relays[0].clock
        #expect(await eventually { socket.sentMessages.count >= 1 })
        #expect(await eventually {
            clock.pendingWaits.contains(where: Self.isAMinute) || socket.sentMessages.count > 1
        })
        #expect(clock.pendingWaits.contains(where: Self.isAMinute))
        #expect(socket.sentMessages.count == 1)
        await harness.pool.stop()
    }

    /// Whether `wait` is a minute, as one write's refill is at the slowest.
    static func isAMinute(_ wait: Duration) -> Bool {
        wait > .milliseconds(59_999) && wait < .milliseconds(60_001)
    }

    @Test func aPublishWhoseWriteDoesntComeWithinTwoMinutesTimesOutAndSendsNothing() async throws {
        // A relay can publish a bucket that holds every publish to it for as long as it likes, so a publish waits two
        // minutes at most for its write. At one write a minute, four publishes a second apart get their writes at 0,
        // 60, 120 and 180 seconds: the fourth would wait 177.
        let informed = try InformedRelay(Self.publishing(#""network":{"burst":1,"refill_per_second":0.00001}"#))
        let harness = PlanHarness([informed.url], information: informed.fetcher)
        let socket = try #require(try await harness.open().first)
        _ = await harness.pool.information(for: informed.url)
        let clock = harness.relays[0].clock
        let budget = try #require(harness.relays[0].relay.writeBudget?.budget)
        var events: [Event] = []
        var publishing: [Task<PublishResult, Never>] = []
        for index in 0..<4 {
            let event = try makeEvent("a second apart \(index)")
            events.append(event)
            publishing.append(Task { await harness.pool.publish(event, plan: PublishPlan(priority: .high)) })
            // The first takes the one write there is, and each later one queues behind those before it: the refills
            // count from the first, and go to the others in order, only once each has before the clock moves. Each
            // later one's two-minute limit, timed in a task of its own, must be running by then too.
            #expect(await eventually {
                await budget.waitingCount == index && socket.sentMessages.count == 1
                    && (index == 0 || clock.pendingWaits.contains(.seconds(120)))
            })
            clock.advance(by: .seconds(1))
        }
        // Each accepted publish ends before the clock moves on, past the 10 seconds it waits for its answer.
        try await accept(events[0], of: publishing[0], on: socket)

        // A refill takes a hair over a minute, as a rate of a sixtieth a second counts: the clock goes a second past.
        clock.advance(by: .seconds(57))
        try await accept(events[1], of: publishing[1], on: socket)
        clock.advance(by: .seconds(60))
        try await accept(events[2], of: publishing[2], on: socket)

        // At 121 seconds the fourth still waits for its write, until two minutes from its start at 3.
        #expect(clock.pendingWaits.contains(.seconds(2)))
        clock.advance(by: .seconds(2))
        let result = await publishing[3].cancellableValue
        #expect(result.outcomes == [informed.url: .timedOut])
        #expect(result.verdict == .retry(after: nil))
        #expect(try sentEvents(on: socket) == Array(events[0..<3]))
        await harness.pool.stop()
    }

    /// Takes the next message on `socket`, expects it to be `event`, accepts it, and expects `publishing` to end with
    /// the event accepted.
    func accept(_ event: Event, of publishing: Task<PublishResult, Never>, on socket: ScriptedSocket) async throws {
        #expect(try await socket.nextClientMessage() == .event(event))
        socket.acknowledge(event)
        #expect(await publishing.cancellableValue.verdict == .accepted)
    }

    @Test func aRelayMadeWithoutPacingIsntPacedWhateverItPublishes() async throws {
        let informed = try InformedRelay(Self.publishing(#""key":{"burst":20,"refill_per_second":0.2}"#))
        let relay = RelayHarness(url: informed.url, pacing: nil)
        let pool = RelayPool(
            relays: [relay.relay],
            information: informed.fetcher,
            clock: ManualClock(),
            now: { fixedNow }
        )
        await pool.start()
        let socket = try await relay.server.nextSocket()
        socket.accept()
        await relay.relay.waitUntil { $0 == .open }
        _ = await pool.information(for: informed.url)

        _ = try publish(25, under: PublishPlan(priority: .low), to: pool)

        #expect(await eventually { socket.sentMessages.count >= 25 })
        #expect(relay.clock.pendingWaits.allSatisfy { $0 == .seconds(10) })
        await pool.stop()
    }

    // MARK: The plan's priority

    @Test func aPlansPriorityReachesEachRelaysWrite() async throws {
        let harness = PlanHarness([relayURL])
        let socket = try #require(try await harness.open().first)
        _ = try publish(20, under: PublishPlan(priority: .low), to: harness.pool)
        #expect(await eventually { socket.sentMessages.count >= 20 })

        // With 10 left, a low write waits for a refill while an urgent one goes.
        _ = try publish(1, named: "waits", under: PublishPlan(priority: .low), to: harness.pool)
        await waitForAPacedWrite(on: harness.relays[0].clock, orMoreThan: 20, on: socket)
        #expect(socket.sentMessages.count == 20)
        let typed = try makeEvent("just typed")
        let publishing = Task { await harness.pool.publish(typed, plan: PublishPlan(priority: .high)) }

        #expect(await eventually { socket.sentMessages.count >= 21 })
        #expect(try sentEvents(on: socket).last == typed)
        socket.acknowledge(typed)
        #expect(await publishing.value.verdict == .accepted)
        #expect(socket.sentMessages.count == 21)
        await harness.pool.stop()
    }
}
