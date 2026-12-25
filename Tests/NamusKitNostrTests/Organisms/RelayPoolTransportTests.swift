import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// An outbox transport over relays, used as an outbox uses it: each item's event is made and signed only when it's
/// sent, the same event goes again until the relays have it, and what the relays answer becomes what the outbox does
/// next.
@Suite(.timeLimit(.minutes(1)))
struct RelayPoolTransportTests {
    let clock = ManualClock()
    let signer = FakeSigner(alice)
    let relay: InMemoryRelay

    init() {
        relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
    }

    /// A note to send, its words the payload.
    static let item = Outbox.Item(id: "note-1", destination: "everyone", payload: Data("Hello".utf8))

    /// A transport over `relays`, under `plan`, that makes each item a note of its payload's words, dated `datedBack`
    /// before it's made, mined to the work asked for, and signed by the test's signer.
    func transport(
        over relays: any RelayService,
        plan: PublishPlan = PublishPlan(),
        datedBack: Duration = .zero
    ) -> RelayPoolTransport {
        RelayPoolTransport(
            relays: relays,
            store: InMemoryFileStore(),
            plan: { _ in plan },
            now: { [clock] in clock.date },
            makeEvent: { [signer, clock] item, date, work in
                let note = UnsignedEvent(
                    author: signer.publicKey,
                    kind: .textNote,
                    content: String(bytes: item.payload, encoding: .utf8) ?? "",
                    createdAt: date.addingTimeInterval(-Double(datedBack.components.seconds))
                )
                var mined = note
                if let work {
                    mined = await work.mine(note, clock: clock)
                }
                return try await mined.signed(by: signer)
            }
        )
    }

    // MARK: The same event until the relays have it

    @Test func aRetryAfterALostAnswerSendsTheSameEvent() async throws {
        let relays = LosingAnswers(relay, count: 1)
        let transport = transport(over: relays)

        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(90))
        #expect(await transport.send(Self.item) == .accepted)

        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id == sent.last?.id)
        #expect(await relay.storedEvents.map(\.id) == [try #require(sent.first).id])
        #expect(signer.requests.count == 1)
    }

    @Test func anEventIsMadeWhenItsItemIsSentNotBefore() async throws {
        let transport = transport(over: relay)
        clock.advance(by: .seconds(2 * 86_400))

        #expect(await transport.send(Self.item) == .accepted)

        #expect(await relay.storedEvents.map(\.createdAt) == [clock.date])
    }

    // MARK: What the relays' answers mean for the outbox

    @Test(arguments: [
        (PublishVerdict.accepted, Outbox.SendOutcome.accepted),
        (.held(RelayReason("restricted: held for review")), .accepted),
        (.retry(after: .seconds(30)), .rateLimited(retryAfter: .seconds(30))),
        (.retry(after: nil), .unavailable),
        (.refused(RelayReason("blocked: not here")), .refused),
        (.refusedLocally(.expired), .refused),
        (.refusedLocally(.tooLarge), .refused)
    ])
    func eachVerdictTellsTheOutboxWhatToDo(verdict: PublishVerdict, outcome: Outbox.SendOutcome) async {
        let transport = transport(over: ScriptedRelays([verdict]))

        #expect(await transport.send(Self.item) == outcome)
    }

    /// A store the event is made with that fails as the device is now leaves the item for later; one that fails as it
    /// always will, such as a build without the keychain entitlement, refuses the try, so the outbox gives up on the
    /// item after its attempts instead of trying it until it expires.
    @Test(arguments: [
        (CoreError.deviceLocked, Outbox.SendOutcome.unavailable),
        (.timedOut, .unavailable),
        (.outOfSpace, .unavailable),
        (.missingEntitlement, .refused),
        (.permissionDenied, .refused),
        (.invalidPath("signed-events/"), .refused),
        (.pathConflict("signed-events"), .refused),
        (.unexpected(domain: "NSOSStatusErrorDomain", code: -34_018), .refused)
    ])
    func eachCoreErrorTellsTheOutboxWhatToDo(error: CoreError, outcome: Outbox.SendOutcome) async {
        let transport = RelayPoolTransport(
            relays: relay,
            store: InMemoryFileStore(),
            now: { [clock] in clock.date },
            makeEvent: { _, _, _ in throw error }
        )

        #expect(await transport.send(Self.item) == outcome)
        #expect(await relay.receivedEvents.isEmpty)
    }

    @Test func anEventTheRelayHoldsBackIsAccepted() async {
        await relay.setPolicy { _ in RelayReason("restricted: held for review") }
        let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")
        let transport = transport(over: relay, plan: PublishPlan(heldAnswer: held))

        #expect(await transport.send(Self.item) == .accepted)
        let result = try? await transport.publish(Self.item)
        #expect(result?.verdict == .held(RelayReason("restricted: held for review")))
    }

    @Test func aRelayThatAsksToWaitIsLeftAloneForThatLong() async {
        await relay.setPolicy { _ in RelayReason("rate-limited: slow down [writes retry=30]") }
        let transport = transport(over: relay)

        #expect(await transport.send(Self.item) == .rateLimited(retryAfter: .seconds(30)))

        await relay.setPolicy { _ in RelayReason("rate-limited: slow down") }
        #expect(await transport.send(Self.item) == .unavailable)
        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id == sent.last?.id)
    }

    @Test func aRelayThatCantBeReachedLeavesTheItemForLater() async {
        await relay.setReachable(false)
        let transport = transport(over: relay)

        #expect(await transport.send(Self.item) == .unavailable)
    }

    @Test func aRefusalRefusesTheTry() async {
        await relay.setPolicy { _ in RelayReason("blocked: not here") }
        let transport = transport(over: relay)

        #expect(await transport.send(Self.item) == .refused)
    }

    @Test func eachItemGoesAtThePriorityTheOutboxSendsItAt() async {
        let relays = ScriptedRelays([.accepted, .accepted])
        let transport = transport(over: relays, plan: PublishPlan(priority: .high))
        var bulk = Self.item
        bulk.priority = .low

        _ = await transport.send(bulk)
        _ = await transport.send(Self.item)

        #expect(relays.plans.map(\.priority) == [.low, .normal])
    }

    // MARK: In an outbox

    @Test func anItemALinkTookWithNoReceiptFallsBackToTheRelays() async throws {
        let link = DroppingLink()
        let outbox = Outbox(
            transports: [link, transport(over: relay)],
            store: InMemoryFileStore(),
            policy: Outbox.Policy(fallbackDelay: .seconds(30)),
            clock: clock,
            now: { [clock] in clock.date }
        )
        let updates = await outbox.updates()
        try await outbox.start()
        await outbox.add(Self.item)
        for await update in updates where update.state == .accepted {
            break
        }
        #expect(link.sentCount == 1)

        clock.advance(by: .seconds(30))

        #expect(await eventually { await relay.storedEvents.count == 1 })
        await outbox.stop()
    }

    // MARK: Making the event again

    @Test func aKeptEventTooOldForTheRelaysIsMadeAgainInTheSameSend() async throws {
        let relays = ScriptedRelays([.retry(after: nil), .remake(.tooOld), .accepted])
        let transport = transport(over: relays)
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(3 * 86_400))

        #expect(await transport.send(Self.item) == .accepted)

        let sent = relays.events
        #expect(sent.count == 3)
        #expect(sent[0] == sent[1])
        #expect(sent[2].createdAt == clock.date)
        #expect(signer.requests.count == 2)
    }

    @Test func aRelayAskingForMoreWorkGetsTheEventMinedToTheBitsItAsks() async throws {
        let budget = ProofOfWork(targetBits: 8, timeLimit: .seconds(5), fallbackTimeLimit: .seconds(1))
        let relays = ScriptedRelays([.remake(.moreWork(bits: 4)), .accepted])
        let transport = transport(over: relays, plan: PublishPlan(proofOfWork: budget))

        #expect(await transport.send(Self.item) == .accepted)

        let sent = relays.events
        #expect(sent.count == 2)
        #expect(ProofOfWork.credit(of: sent[0]) == 0)
        #expect(ProofOfWork.credit(of: sent[1]) == 4)
    }

    @Test func anEventAlreadyMinedThatStillFallsShortEndsTheTryRefused() async {
        let budget = ProofOfWork(targetBits: 8)
        let relays = ScriptedRelays([.remake(.moreWork(bits: 4)), .remake(.moreWork(bits: 6))])
        let transport = transport(over: relays, plan: PublishPlan(proofOfWork: budget))

        #expect(await transport.send(Self.item) == .refused)
        #expect(relays.events.count == 2)
    }

    @Test func aSendCancelledAsTheRelaysAskForANewEventEndsWithoutMakingIt() async {
        let transport = transport(over: CancellingRelays(.remake(.moreWork(bits: 4))))

        let outcome = await Task { await transport.send(Self.item) }.value

        #expect(outcome == .unavailable)
        #expect(signer.requests.count == 1)
    }

    // MARK: Dates the relays judge

    /// A relay that refuses, as too old for its dates, an event dated more than `window` before its own date, which
    /// runs `ahead` of the test's clock.
    func relay(window: Duration, ahead: Duration = .zero) -> InMemoryRelay {
        let relayNow: @Sendable () -> Date = { [clock] in clock.date.addingTimeInterval(ahead.timeInterval) }
        return InMemoryRelay(url: relayURL, now: relayNow) { event in
            relayNow().timeIntervalSince(event.createdAt) > window.timeInterval
                ? RelayReason("invalid: created_at is too old [dates.past]")
                : nil
        }
    }

    @Test func anEventThatWaitedPastAFifteenMinuteWindowIsMadeAgainOnce() async throws {
        let relay = relay(window: .seconds(15 * 60))
        await relay.setReachable(false)
        let transport = transport(over: relay)
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(20 * 60))
        await relay.setReachable(true)

        #expect(await transport.send(Self.item) == .accepted)

        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(await relay.storedEvents.map(\.createdAt) == [clock.date])
    }

    @Test(arguments: [Duration.seconds(15 * 60), .seconds(3 * 86_400)])
    func anEventMadeNowThatsStillTooOldIsRefusedNotMadeAgain(window: Duration) async {
        let relay = relay(window: window, ahead: window + .seconds(3_600))
        let transport = transport(over: relay)

        #expect(await transport.send(Self.item) == .refused)

        #expect(await relay.receivedEvents.count == 1)
    }

    @Test(arguments: [Duration.seconds(15 * 60), .seconds(3 * 86_400)])
    func aKeptEventMadeAgainThatsStillTooOldIsRefused(window: Duration) async {
        let relay = relay(window: window, ahead: window + .seconds(3_600))
        await relay.setReachable(false)
        let transport = transport(over: relay)
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(60))
        await relay.setReachable(true)

        #expect(await transport.send(Self.item) == .refused)

        let sent = await relay.receivedEvents
        #expect(sent.count == 2)
        #expect(sent.first?.id != sent.last?.id)
    }

    @Test func aKeptEventWithinAThreeDayWindowGoesAsItIs() async throws {
        let relay = relay(window: .seconds(3 * 86_400))
        await relay.setReachable(false)
        let transport = transport(over: relay)
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(2 * 86_400))
        await relay.setReachable(true)

        #expect(await transport.send(Self.item) == .accepted)

        #expect(await relay.storedEvents.map(\.createdAt) == [clock.startDate])
        #expect(signer.requests.count == 1)
    }

    // MARK: A gift wrap's back-dating

    @Test func aWrapDatedTwoDaysBackIsSentAsItIsForItsRemainingDay() async throws {
        let relay = relay(window: .seconds(3 * 86_400))
        await relay.setReachable(false)
        let transport = transport(over: relay, datedBack: .seconds(2 * 86_400))
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(12 * 3_600))
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(11 * 3_600))
        await relay.setReachable(true)

        #expect(await transport.send(Self.item) == .accepted)

        let wrap = try #require(await relay.storedEvents.first)
        #expect(wrap.createdAt == clock.startDate.addingTimeInterval(-2 * 86_400))
        #expect(signer.requests.count == 1)
    }

    @Test func aWrapDatedTwoDaysBackIsMadeAgainOnceItsDayIsOver() async throws {
        let relay = relay(window: .seconds(3 * 86_400))
        await relay.setReachable(false)
        let transport = transport(over: relay, datedBack: .seconds(2 * 86_400))
        #expect(await transport.send(Self.item) == .unavailable)
        clock.advance(by: .seconds(25 * 3_600))
        await relay.setReachable(true)

        #expect(await transport.send(Self.item) == .accepted)

        let wrap = try #require(await relay.storedEvents.first)
        #expect(wrap.createdAt == clock.date.addingTimeInterval(-2 * 86_400))
        #expect(await relay.receivedEvents.count == 2)
    }
}
