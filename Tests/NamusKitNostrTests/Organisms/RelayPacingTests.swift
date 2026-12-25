import Foundation
import NamusKitAPI
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

extension RelayHarness {
    /// A relay at `url` paced by `pacing`, on the harness's scripted server and manual clock, presenting `credentials`.
    init(
        url: URL = relayURL,
        pacing: Relay.Pacing?,
        credentials: [RelayCredential] = [],
        log: Log = .disabled
    ) {
        relay = Relay(
            url: url,
            connector: server,
            networkMonitor: nil,
            credentials: credentials,
            configuration: .testing,
            pacing: pacing,
            clock: clock,
            now: { fixedNow },
            log: log
        )
    }
}

extension Task where Failure == Never {
    /// The task's value, cancelling the task when the caller is cancelled, as a test is at its time limit: a publish
    /// that never ends then fails its test rather than holding up the run.
    var cancellableValue: Success {
        get async {
            await withTaskCancellationHandler { await value } onCancel: { cancel() }
        }
    }
}

/// Pacing at one relay (CL4): every event takes a write from the relay's budget before it goes, the most urgent first,
/// while logins, subscriptions and their ends take none. By default the budget holds 30 writes and refills by 1.5 a
/// second, normal writes leave the last 3 for urgent ones, and low ones the last 10.
@Suite(.timeLimit(.minutes(1)))
struct RelayPacingTests {
    /// Whether `wait` is the time one write takes to refill at 1.5 a second: two thirds of a second.
    static func isOneRefill(_ wait: Duration) -> Bool {
        wait > .milliseconds(666) && wait < .milliseconds(667)
    }

    /// A budget of one write that refills every 2 seconds, so a second write waits 2 seconds.
    static let oneEveryTwoSeconds = Relay.Pacing(burst: 1, refillPerSecond: 0.5)

    /// Publishes `count` events at `priority`, each in its own task, and returns once the relay has sent every one of
    /// them on `socket`.
    @discardableResult
    func publish(
        _ count: Int,
        at priority: WriteBudget.Priority,
        to harness: RelayHarness,
        on socket: ScriptedSocket
    ) async throws -> Set<Event.ID> {
        var published: Set<Event.ID> = []
        for index in 0..<count {
            let event = try makeEvent("\(priority) \(index)")
            published.insert(event.id)
            Task { await harness.relay.publish(event, priority: priority) }
        }
        var sent: Set<Event.ID> = []
        for _ in 0..<count {
            guard case .event(let event) = try await socket.nextClientMessage() else {
                Issue.record("Expected an event")
                return sent
            }
            sent.insert(event.id)
        }
        #expect(sent == published)
        return published
    }

    /// Returns once the relay's budget has a write waiting for a refill: a wait shorter than a publish's timeout.
    func waitForAPacedWrite(on harness: RelayHarness) async {
        #expect(await eventually { harness.clock.pendingWaits.contains { $0 < .seconds(10) } })
    }

    // MARK: The default

    @Test func theDefaultIsHalfACommonRelaysBudget() {
        let pacing = Relay.Pacing()
        #expect(pacing.burst == 30)
        #expect(pacing.refillPerSecond == 1.5)
        #expect(pacing.reserves == [.normal: 3, .low: 10])
        #expect(pacing.maximumRetryAfter == .seconds(60))
        #expect(pacing.maximumWait == .seconds(120))
    }

    @Test func ofThirtyOneUrgentWritesTheLastWaitsTwoThirdsOfASecond() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing())
        let socket = try await harness.open()
        try await publish(30, at: .high, to: harness, on: socket)

        let last = try makeEvent("the 31st")
        let publishing = Task { await harness.relay.publish(last, priority: .high) }
        #expect(await eventually { harness.clock.pendingWaits.contains(where: Self.isOneRefill) })
        #expect(socket.sentMessages.count == 30)

        harness.clock.advance(by: .milliseconds(666))
        #expect(harness.clock.pendingWaits.first.map { $0 < .milliseconds(1) } == true)
        #expect(socket.sentMessages.count == 30)
        harness.clock.advance(by: .milliseconds(1))
        #expect(try await socket.nextClientMessage() == .event(last))
        socket.acknowledge(last)
        #expect(await publishing.value == .accepted(RelayReason("")))
        await harness.relay.stop()
    }

    @Test func normalWritesLeaveTheLastThreeForUrgentOnes() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing())
        let socket = try await harness.open()
        try await publish(27, at: .normal, to: harness, on: socket)

        let waiting = try makeEvent("the 28th")
        Task { await harness.relay.publish(waiting, priority: .normal) }
        await waitForAPacedWrite(on: harness)
        #expect(socket.sentMessages.count == 27)

        try await publish(3, at: .high, to: harness, on: socket)
        #expect(socket.sentMessages.count == 30)
        await harness.relay.stop()
    }

    @Test func lowWritesWaitWithTenLeftWhileAnUrgentOneGoes() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing())
        let socket = try await harness.open()
        try await publish(20, at: .low, to: harness, on: socket)

        let waiting = try makeEvent("the 21st")
        Task { await harness.relay.publish(waiting, priority: .low) }
        await waitForAPacedWrite(on: harness)
        #expect(socket.sentMessages.count == 20)

        let typed = try makeEvent("just typed")
        let publishing = Task { await harness.relay.publish(typed, priority: .high) }
        #expect(try await socket.nextClientMessage() == .event(typed))
        socket.acknowledge(typed)
        #expect(await publishing.value.isAccepted)
        #expect(socket.sentMessages.count == 21)
        await harness.relay.stop()
    }

    @Test func withoutPacingNoWriteWaits() async throws {
        let harness = RelayHarness(pacing: nil)
        let socket = try await harness.open()

        try await publish(40, at: .low, to: harness, on: socket)

        #expect(harness.clock.pendingWaits.allSatisfy { $0 == .seconds(10) })
        await harness.relay.stop()
    }

    // MARK: What takes a write

    @Test func onlyEventsTakeAWriteNotSubscriptionsTheirEndsOrLogins() async throws {
        let harness = RelayHarness(
            pacing: Self.oneEveryTwoSeconds,
            credentials: [RelayCredential(signer: LocalSigner(alice))]
        )
        let socket = try await harness.open()
        try await publish(1, at: .high, to: harness, on: socket)
        let waiting = try makeEvent("waits for a refill")
        Task { await harness.relay.publish(waiting, priority: .high) }
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(2)) })

        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))
        await harness.relay.unsubscribe(subscription)
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: "all"))
        socket.deliver(.challenge("challenge-1"))
        _ = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)

        #expect(socket.sentMessages.count == 4)
        #expect(harness.clock.pendingWaits.contains(.seconds(2)))
        await harness.relay.stop()
    }

    // MARK: Refused as too many

    /// Publishes `event` urgently on the open `socket`, which refuses it as too many with `message`, and returns once
    /// the publish has the refusal.
    func refuseAsTooMany(
        _ event: Event,
        _ message: String,
        in harness: RelayHarness,
        on socket: ScriptedSocket
    ) async throws {
        let publishing = Task { await harness.relay.publish(event, priority: .high) }
        #expect(try await socket.nextClientMessage() == .event(event))
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason(message)))
        #expect(await publishing.value == .refused(RelayReason(message)))
    }

    /// Publishes `next` urgently, and expects it to wait `hold` with the budget empty, then one refill, before it goes.
    func expectHeld(
        _ next: Event,
        for hold: Duration,
        in harness: RelayHarness,
        on socket: ScriptedSocket
    ) async throws {
        let sent = socket.sentMessages.count
        let publishing = Task { await harness.relay.publish(next, priority: .high) }
        #expect(await eventually { socket.sentMessages.count > sent || harness.clock.pendingWaits.contains(hold) })
        #expect(socket.sentMessages.count == sent)
        #expect(harness.clock.pendingWaits.contains(hold))

        harness.clock.advance(by: hold)
        #expect(await eventually {
            socket.sentMessages.count > sent || harness.clock.pendingWaits.contains(where: Self.isOneRefill)
        })
        #expect(socket.sentMessages.count == sent)
        harness.clock.advance(by: .seconds(1))
        #expect(try await socket.nextClientMessage() == .event(next))
        socket.acknowledge(next)
        #expect(await publishing.value.isAccepted)
    }

    @Test func aRefusalAsTooManyHoldsEveryWriteForTheWaitTheRelayAsks() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing())
        let socket = try await harness.open()

        try await refuseAsTooMany(
            makeEvent("too many"), "rate-limited: slow down [rate.network retry=3]", in: harness, on: socket
        )

        try await expectHeld(makeEvent("next"), for: .seconds(3), in: harness, on: socket)
    }

    @Test func aRefusalAsTooManyWithNoWaitHoldsEveryWriteForASecond() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing())
        let socket = try await harness.open()

        try await refuseAsTooMany(makeEvent("too many"), "rate-limited: slow down", in: harness, on: socket)

        try await expectHeld(makeEvent("next"), for: .seconds(1), in: harness, on: socket)
    }

    @Test func aWaitLongerThanThePacingsMaximumHoldsWritesOnlyForTheMaximum() async throws {
        let harness = RelayHarness(pacing: Relay.Pacing(maximumRetryAfter: .seconds(60)))
        let socket = try await harness.open()

        try await refuseAsTooMany(
            makeEvent("too many"),
            "rate-limited: come back tomorrow [rate.network retry=86400]",
            in: harness,
            on: socket
        )

        try await expectHeld(makeEvent("next"), for: .seconds(60), in: harness, on: socket)
    }

    @Test func withoutPacingARefusalAsTooManyHoldsNoWrite() async throws {
        let harness = RelayHarness(pacing: nil)
        let socket = try await harness.open()
        try await refuseAsTooMany(
            makeEvent("too many"), "rate-limited: slow down [rate.network retry=3]", in: harness, on: socket
        )

        let next = try makeEvent("next")
        let publishing = Task { await harness.relay.publish(next, priority: .high) }
        #expect(try await socket.nextClientMessage() == .event(next))
        socket.acknowledge(next)
        #expect(await publishing.value.isAccepted)
    }

    // MARK: Waiting for a write

    @Test func aPublishsTimeoutStartsOnceItHasItsWrite() async throws {
        // One write every 16 seconds, longer than the 10 a publish waits for its answer.
        let harness = RelayHarness(pacing: Relay.Pacing(burst: 1, refillPerSecond: 0.0625))
        let socket = try await harness.open()
        let first = try makeEvent("first")
        let publishingFirst = Task { await harness.relay.publish(first) }
        #expect(try await socket.nextClientMessage() == .event(first))
        socket.acknowledge(first)
        #expect(await publishingFirst.value.isAccepted)

        let second = try makeEvent("second")
        let publishingSecond = Task { await harness.relay.publish(second) }
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(16)) })
        harness.clock.advance(by: .seconds(16))

        #expect(try await socket.nextClientMessage() == .event(second))
        socket.acknowledge(second)
        #expect(await publishingSecond.value == .accepted(RelayReason("")))
    }

    @Test func aPublishWaitingForItsWriteEndsWhenCancelledOrStoppedAndSendsNothing() async throws {
        let harness = RelayHarness(pacing: Self.oneEveryTwoSeconds)
        let socket = try await harness.open()
        try await publish(1, at: .high, to: harness, on: socket)

        let first = try makeEvent("cancelled")
        let cancelled = Task { await harness.relay.publish(first) }
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(2)) })
        cancelled.cancel()
        #expect(await cancelled.value == .failed(.cancelled))

        let second = try makeEvent("stopped")
        let stopped = Task { await harness.relay.publish(second) }
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(2)) })
        await harness.relay.stop()
        #expect(await stopped.value == .failed(.stopped))
        #expect(socket.sentMessages.count == 1)
    }

    @Test func aPublishWhoseWriteDoesntComeWithinThePacingsMaximumWaitTimesOutAndSendsNothing() async throws {
        // One write every 16 seconds, and a publish waits 5 at most for one.
        let harness = RelayHarness(pacing: Relay.Pacing(burst: 1, refillPerSecond: 0.0625, maximumWait: .seconds(5)))
        let socket = try await harness.open()
        try await publish(1, at: .high, to: harness, on: socket)

        let late = try makeEvent("no write in time")
        let publishing = Task { await harness.relay.publish(late, priority: .high) }
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(5)) })
        harness.clock.advance(by: .seconds(5))

        #expect(await publishing.cancellableValue == .timedOut)
        #expect(socket.sentMessages.count == 1)
    }

    // MARK: Sending again

    @Test func anEventSentAgainOnANewSocketTakesNoSecondWrite() async throws {
        // Two writes, one more every 16 seconds: the publish takes one, as an event sent again is the same publish.
        let harness = RelayHarness(pacing: Relay.Pacing(burst: 2, refillPerSecond: 0.0625))
        let first = try await harness.open()
        let event = try makeEvent("sent again")
        let publishing = Task { await harness.relay.publish(event, priority: .high) }
        #expect(try await first.nextClientMessage() == .event(event))
        #expect(await eventually { harness.relay.isWaitingForAnAnswer(to: event) })

        let second = try await harness.reconnect(after: first)
        #expect(try await second.nextClientMessage() == .event(event))
        second.acknowledge(event)
        #expect(await publishing.cancellableValue.isAccepted)

        // The second write is still there for the next publish, which goes at once.
        try await publish(1, at: .high, to: harness, on: second)
        await harness.relay.stop()
    }
}
