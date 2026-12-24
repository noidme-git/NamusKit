import Foundation
import NamusKitAPI
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Relays on scripted servers in one pool, each relay with a clock of its own, the pool's date at ``fixedNow``.
struct PlanHarness {
    let relays: [RelayHarness]
    let pool: RelayPool

    /// A pool of a relay at each of `urls`, reading their information through `information` if it's given.
    init(
        _ urls: [URL] = [relayURL, otherRelayURL],
        information: RelayInformationFetcher? = nil,
        configuration: RelayPool.Configuration = RelayPool.Configuration()
    ) {
        relays = urls.map { RelayHarness(url: $0) }
        pool = RelayPool(
            relays: relays.map(\.relay),
            configuration: configuration,
            information: information,
            clock: ManualClock(),
            now: { fixedNow }
        )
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
}

/// A stub relay serving `document` as its information (NIP-11) to a fetcher, its clock `ahead` of the device's.
struct InformedRelay {
    let server: StubServer
    let fetcher: RelayInformationFetcher
    let url: URL

    init(_ document: String, ahead: TimeInterval? = nil) throws {
        var headers = ["Content-Type": "application/nostr+json"]
        if let ahead {
            headers["Date"] = fixedNow.addingTimeInterval(ahead).formatted(Date.HTTPFormatStyle())
        }
        let answerHeaders = headers
        server = StubServer { _ in .text(document, headers: answerHeaders) }
        fetcher = RelayInformationFetcher(route: server.makeRoute(), clock: ManualClock(), now: { fixedNow })
        url = try #require(URL(string: "wss://\(server.host)/"))
    }
}

/// Publishing under a plan: the plan's values, what each relay's answer means for the verdict, and the events a pool
/// doesn't send because a relay would refuse them.
@Suite(.timeLimit(.minutes(1)))
struct PublishPlanTests {
    /// A plan that needs the first relay, the other optional.
    static let firstNeeded = PublishPlan(acceptance: .these([relayURL]))

    /// The held answer a relay that reviews events gives.
    static let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

    /// An event dated `seconds` before ``fixedNow``.
    static func event(agedSeconds seconds: TimeInterval) throws -> Event {
        try makeEvent(at: fixedNow.addingTimeInterval(-seconds))
    }

    /// Publishes `event` under `plan`, answering it on each socket with the answer given for it, `nil` for none.
    func publish(
        _ event: Event,
        plan: PublishPlan,
        in harness: PlanHarness,
        on sockets: [ScriptedSocket],
        answers: [RelayMessage?]
    ) async throws -> PublishResult {
        let publishing = Task { await harness.pool.publish(event, plan: plan) }
        for (socket, answer) in zip(sockets, answers) {
            #expect(try await socket.nextClientMessage() == .event(event))
            if let answer {
                socket.deliver(answer)
            }
        }
        return await publishing.value
    }

    /// The relay's OK for `event`: accepted, or refused with `message`.
    func ok(_ event: Event, accepted: Bool = false, _ message: String = "") -> RelayMessage {
        .eventResult(eventID: event.id, isAccepted: accepted, reason: RelayReason(message))
    }

    /// Checks that `socket` was sent nothing before `next`, the event published after: so the event before it never
    /// went out.
    func expectNothingSent(on socket: ScriptedSocket, before next: Event, in pool: RelayPool) async throws {
        let publishing = Task { await pool.publish(next, plan: PublishPlan()) }
        #expect(try await socket.nextClientMessage() == .event(next))
        socket.acknowledge(next)
        _ = await publishing.value
    }

    // MARK: The plan

    @Test func aPlanByDefaultGoesToEveryRelayAndNeedsAnyOne() {
        let plan = PublishPlan()
        #expect(plan.relays == nil)
        #expect(plan.acceptance == .anyOne)
        #expect(plan.priority == .normal)
        #expect(plan.proofOfWork == nil)
        #expect(plan.heldAnswer == nil)
    }

    @Test func aPlanKeepsWhatItsGiven() {
        let plan = PublishPlan(
            relays: [otherRelayURL],
            acceptance: .these([relayURL]),
            priority: .high,
            proofOfWork: ProofOfWork(targetBits: 12),
            heldAnswer: Self.held
        )
        #expect(plan.relays == [otherRelayURL])
        #expect(plan.acceptance == .these([relayURL]))
        #expect(plan.priority == .high)
        #expect(plan.proofOfWork == ProofOfWork(targetBits: 12))
        #expect(plan.heldAnswer == Self.held)
    }

    @Test(
        "A verdict describes itself with the relay's code only",
        arguments: [
            (PublishVerdict.accepted, "accepted"),
            (.held(RelayReason("restricted: held for alice")), "held (restricted)"),
            (.retry(after: .seconds(3)), "retry after 3.0 seconds"),
            (.retry(after: nil), "retry"),
            (.refused(RelayReason("blocked: alice is banned")), "refused (blocked)"),
            (.remake(.tooOld), "remake (too old)"),
            (.remake(.moreWork(bits: 20)), "remake (more work: 20 bits)"),
            (.refusedLocally(.expired), "refused locally (expired)"),
            (.refusedLocally(.tooLarge), "refused locally (too large)")
        ]
    )
    func aVerdictDescribesItselfWithTheCodeOnly(verdict: PublishVerdict, description: String) {
        #expect(verdict.description == description)
    }

    @Test func aResultKeepsWhatItsGiven() throws {
        let event = try makeEvent()
        let result = PublishResult(eventID: event.id, outcomes: [relayURL: .timedOut], verdict: .retry(after: nil))
        #expect(result.eventID == event.id)
        #expect(result.outcomes == [relayURL: .timedOut])
        #expect(result.verdict == .retry(after: nil))
    }

    // MARK: The relays' answers

    @Test func theNeededRelayRefusingIsARefusalThoughAnOptionalOneAccepts() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()
        let refusal = RelayReason("invalid: phone numbers aren't allowed [content.phone@content]")

        let result = try await publish(
            event, plan: Self.firstNeeded, in: harness, on: sockets,
            answers: [.eventResult(eventID: event.id, isAccepted: false, reason: refusal), ok(event, accepted: true)]
        )

        #expect(result.verdict == .refused(refusal))
        #expect(result.eventID == event.id)
        #expect(result.outcomes == [relayURL: .refused(refusal), otherRelayURL: .accepted(RelayReason(""))])
    }

    @Test func aDuplicateFromTheNeededRelayIsAccepted() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.firstNeeded, in: harness, on: sockets,
            answers: [ok(event, "duplicate: already have it"), ok(event, "blocked: not here")]
        )

        #expect(result.verdict == .accepted)
    }

    @Test func theHeldAnswerIsHeld() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()
        let plan = PublishPlan(acceptance: .these([relayURL]), heldAnswer: Self.held)
        let hold = RelayReason("restricted: held for review [hold.new-key]")

        let result = try await publish(
            event, plan: plan, in: harness, on: sockets,
            answers: [.eventResult(eventID: event.id, isAccepted: false, reason: hold), ok(event, accepted: true)]
        )

        #expect(result.verdict == .held(hold))
    }

    @Test func withoutAHeldAnswerInThePlanAHoldIsARefusal() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(event, "restricted: held for review")]
        )

        #expect(result.verdict == .refused(RelayReason("restricted: held for review")))
    }

    @Test func twoNeededRelaysOneTimingOutIsARetry() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()
        let silent = harness.relays[1]

        let publishing = Task { await harness.pool.publish(event, plan: PublishPlan(acceptance: .all)) }
        for socket in sockets {
            #expect(try await socket.nextClientMessage() == .event(event))
        }
        sockets[0].acknowledge(event)
        #expect(await eventually { silent.clock.pendingWaits.contains(.seconds(10)) })
        silent.clock.advance(by: .seconds(10))
        let result = await publishing.value

        #expect(result.verdict == .retry(after: nil))
        #expect(result.outcomes == [relayURL: .accepted(RelayReason("")), otherRelayURL: .timedOut])
    }

    @Test func aRateLimitWithAWaitIsARetryAfterIt() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.firstNeeded, in: harness, on: sockets,
            answers: [ok(event, "rate-limited: slow down [rate.network retry=3]"), ok(event, accepted: true)]
        )

        #expect(result.verdict == .retry(after: .seconds(3)))
    }

    @Test func everyRelayNeededWaitsForTheLongestWait() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(acceptance: .all), in: harness, on: sockets,
            answers: [ok(event, "rate-limited: slow [rate.network retry=3]"), ok(event, "error: busy [load retry=5]")]
        )

        #expect(result.verdict == .retry(after: .seconds(5)))
    }

    @Test func anyOneRelayWaitsForTheShortestWait() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets,
            answers: [ok(event, "rate-limited: slow [rate.network retry=3]"), ok(event, "error: busy [load retry=5]")]
        )

        #expect(result.verdict == .retry(after: .seconds(3)))
    }

    @Test func anyOneAcceptingIsEnoughWhenAnyOneIs() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets,
            answers: [ok(event, "blocked: not here"), ok(event, accepted: true)]
        )

        #expect(result.verdict == .accepted)
    }

    @Test func aRelayThatMayStillTakeItBeatsARefusalWhenAnyOneIsEnough() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets,
            answers: [ok(event, "blocked: not here"), ok(event, "error: try again later")]
        )

        #expect(result.verdict == .retry(after: nil))
    }

    @Test func aRefusalBeatsARetryWhenEveryRelayIsNeeded() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(acceptance: .all), in: harness, on: sockets,
            answers: [ok(event, "error: try again later"), ok(event, "blocked: not here")]
        )

        #expect(result.verdict == .refused(RelayReason("blocked: not here")))
    }

    @Test func aHoldCountsWhenEveryRelayIsNeededOnlyOnceNoneIsLeftToRetry() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()
        let plan = PublishPlan(acceptance: .all, heldAnswer: Self.held)

        let result = try await publish(
            event, plan: plan, in: harness, on: sockets,
            answers: [ok(event, "restricted: held for review"), ok(event, "rate-limited: slow down")]
        )

        #expect(result.verdict == .retry(after: nil))
    }

    @Test func aNeededRelayThePoolDoesntHaveIsARetryAndNothingIsSent() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent()
        let elsewhere = try #require(URL(string: "wss://relay.example.net"))

        let result = await harness.pool.publish(event, plan: PublishPlan(acceptance: .these([elsewhere])))

        #expect(result.verdict == .retry(after: nil))
        #expect(result.outcomes.isEmpty)
        try await expectNothingSent(on: sockets[0], before: makeEvent("next"), in: harness.pool)
    }

    @Test func aPlanThatReachesNoRelayIsARetry() async throws {
        let pool = RelayPool(clock: ManualClock(), now: { fixedNow })
        let result = await pool.publish(try makeEvent(), plan: PublishPlan())
        #expect(result.verdict == .retry(after: nil))
        #expect(result.outcomes.isEmpty)
    }

    @Test func theNeededRelaysGetTheEventWhateverThePlansRelaysAre() async throws {
        let harness = PlanHarness()
        let sockets = try await harness.open()
        let event = try makeEvent()
        let plan = PublishPlan(relays: [otherRelayURL], acceptance: .these([relayURL]))

        let result = try await publish(
            event, plan: plan, in: harness, on: sockets, answers: [ok(event, accepted: true), ok(event, accepted: true)]
        )

        #expect(result.verdict == .accepted)
        #expect(Set(result.outcomes.keys) == [relayURL, otherRelayURL])
    }
}
