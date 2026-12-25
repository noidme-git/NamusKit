import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// An in-memory relay, used through the ``RelayService`` seam as readers and writers use it: it keeps events as
/// NIP-01 says, answers each publish as a relay does, and serves subscriptions their stored events, the end of them,
/// then new events, on a date the test moves.
@Suite(.timeLimit(.minutes(1)))
struct InMemoryRelayTests {
    let clock = ManualClock()
    let relay: InMemoryRelay

    init() {
        relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
    }

    /// An event by `key` dated `seconds` after the clock's start.
    func event(
        _ content: String = "hello",
        by key: PrivateKey = alice,
        kind: Event.Kind = .textNote,
        tags: [Event.Tag] = [],
        after seconds: Int = 0
    ) throws -> Event {
        try makeEvent(content, by: key, kind: kind, tags: tags, at: clock.startDate.addingTimeInterval(Double(seconds)))
    }

    /// Publishes `event` through the seam, to any relay, and returns the relay's answer.
    func publish(_ event: Event) async -> PublishOutcome? {
        let service: any RelayService = relay
        return await service.publish(event, plan: PublishPlan()).outcomes[relayURL]
    }

    /// Every update a subscription to `filters` gives up to the end of the stored events.
    func storedUpdates(_ filters: [Filter]) async throws -> [SubscriptionUpdate] {
        let service: any RelayService = relay
        var updates: [SubscriptionUpdate] = []
        for await update in try await service.subscribe(to: filters, on: nil, id: nil, resume: nil) {
            updates.append(update)
            if update == .endOfStoredEvents { break }
        }
        return updates
    }

    /// The events a subscription to `filters` gives before the end of the stored events, in order.
    func stored(_ filters: [Filter] = [Filter()]) async throws -> [Event] {
        try await storedUpdates(filters).compactMap { update in
            if case .event(let event, relay: relayURL) = update { event } else { nil }
        }
    }

    // MARK: Publishing

    @Test func anEventItTakesIsAcceptedKeptAndReceived() async throws {
        let note = try event()

        let result = await (relay as any RelayService).publish(note, plan: PublishPlan())

        #expect(result.eventID == note.id)
        #expect(result.outcomes == [relayURL: .accepted(RelayReason(""))])
        #expect(result.verdict == .accepted)
        #expect(await relay.storedEvents == [note])
        #expect(await relay.receivedEvents == [note])
    }

    @Test func anEventItHasAlreadyIsAnsweredDuplicateAndKeptOnce() async throws {
        let note = try event()
        _ = await publish(note)

        #expect(await publish(note) == .accepted(RelayReason("duplicate: have this event")))
        #expect(await relay.storedEvents == [note])
        #expect(await relay.receivedEvents == [note, note])
    }

    @Test func anEventWhoseSignatureIsntItsAuthorsIsRefusedAsInvalid() async throws {
        let note = try event()
        let other = try event("other")
        let forged = Event(verified: note.unsignedEvent, id: note.id, signature: other.signature)

        #expect(await publish(forged) == .refused(RelayReason("invalid: bad signature")))
        #expect(await relay.storedEvents.isEmpty)
    }

    @Test func anEventWhoseIDIsntItsOwnIsRefusedAsInvalid() async throws {
        let note = try event()
        let other = try event("other")
        let mislabelled = Event(verified: note.unsignedEvent, id: other.id, signature: other.signature)

        #expect(await publish(mislabelled) == .refused(RelayReason("invalid: id mismatch")))
        #expect(await relay.storedEvents.isEmpty)
    }

    @Test func aPlanThatNamesOnlyOtherRelaysSendsItNothing() async throws {
        let note = try event()

        let result = await relay.publish(note, plan: PublishPlan(relays: [otherRelayURL]))

        #expect(result.outcomes.isEmpty)
        #expect(result.verdict == .retry(after: nil))
        #expect(await relay.receivedEvents.isEmpty)
    }

    @Test func aPlanThatNeedsAnotherRelayToo() async throws {
        let note = try event()

        let result = await relay.publish(note, plan: PublishPlan(acceptance: .these([relayURL, otherRelayURL])))

        #expect(result.outcomes.isEmpty)
        #expect(result.verdict == .retry(after: nil))
        #expect(await relay.receivedEvents.isEmpty)
    }

    // MARK: The policy

    @Test func thePolicysReasonRefusesTheEvent() async throws {
        let note = try event()
        await relay.setPolicy { _ in RelayReason("blocked: not on the list") }

        #expect(await publish(note) == .refused(RelayReason("blocked: not on the list")))
        #expect(await relay.storedEvents.isEmpty)
        #expect(await relay.receivedEvents == [note])
    }

    @Test func aHeldAnswerIsHeldUnderAPlanThatKnowsIt() async throws {
        let held = RelayReason("restricted: held for review")
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, policy: { _ in held })
        let plan = PublishPlan(heldAnswer: RelayReason.Pattern(code: .restricted, wordsStartingWith: "held"))
        let note = try event()

        #expect(await relay.publish(note, plan: plan).verdict == .held(held))
        #expect(await relay.storedEvents.isEmpty)

        await relay.setPolicy { _ in nil }
        #expect(await relay.publish(note, plan: plan).verdict == .accepted)
        #expect(await relay.storedEvents == [note])
    }

    @Test func aPowAnswerIsARemakeForThePlansWholeBudgetAsItPublishesNoDifficulty() async throws {
        let pow = RelayReason("pow: difficulty 0 is less than 12")
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, policy: { _ in pow })
        let note = try event()

        let mining = await relay.publish(note, plan: PublishPlan(proofOfWork: ProofOfWork(targetBits: 16))).verdict
        let notMining = await relay.publish(note, plan: PublishPlan()).verdict

        #expect(mining == .remake(.moreWork(bits: 16)))
        #expect(notMining == .refused(pow))
    }

    /// Answers, and the rate limit a pool reads in each.
    static let rateLimits: [(String, PublishResult.RateLimit?)] = [
        ("rate-limited: slow down [writes retry=30]", .answered(retryAfter: .seconds(30))),
        ("rate-limited: slow down", .answered(retryAfter: nil)),
        ("error: busy [load retry=5]", nil),
        ("blocked: not on the list", nil)
    ]

    @Test(arguments: rateLimits)
    func aRateLimitedAnswerIsARateLimitAsAPoolReadsIt(
        answer: String,
        rateLimit: PublishResult.RateLimit?
    ) async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, policy: { _ in RelayReason(answer) })

        #expect(await relay.publish(try event(), plan: PublishPlan()).rateLimit == rateLimit)
    }

    // MARK: Reading

    @Test func aSubscriptionGetsTheStoredMatchesNewestFirstThenTheEnd() async throws {
        let older = try event("older", after: 0)
        let newer = try event("newer", after: 10)
        let reaction = try event("+", kind: .reaction, after: 20)
        for event in [older, newer, reaction] {
            _ = await publish(event)
        }

        let updates = try await storedUpdates([Filter(kinds: [.textNote])])

        #expect(updates == [.event(newer, relay: relayURL), .event(older, relay: relayURL), .endOfStoredEvents])
    }

    @Test func filtersMatchAsNIP01Says() async throws {
        let byAlice = try event("tagged", tags: [.publicKey(bob.publicKey)], after: 0)
        let byBob = try event("plain", by: bob, after: 10)
        let late = try event("late", after: 100)
        for event in [byAlice, byBob, late] {
            _ = await publish(event)
        }
        let start = clock.startDate

        #expect(try await stored([Filter(ids: [byBob.id])]) == [byBob])
        #expect(try await stored([Filter(authors: [alice.publicKey])]) == [late, byAlice])
        #expect(try await stored([Filter(tags: ["p": [bob.publicKey.hexEncodedString()]])]) == [byAlice])
        #expect(try await stored([Filter(since: start.addingTimeInterval(10))]) == [late, byBob])
        #expect(try await stored([Filter(until: start.addingTimeInterval(10))]) == [byBob, byAlice])
        #expect(try await stored([Filter(authors: [])]).isEmpty)
        #expect(try await stored([Filter(ids: [byBob.id]), Filter(ids: [late.id])]) == [late, byBob])
    }

    @Test func aLimitTakesTheNewestOfEachFilterAndTiesGoToTheLowerID() async throws {
        let first = try event("first", after: 0)
        let tied = try [event("tied a", after: 10), event("tied b", after: 10)]
        let reaction = try event("+", kind: .reaction, after: 5)
        for event in tied + [first, reaction] {
            _ = await publish(event)
        }
        let byID = tied.sorted { $0.id.hexEncodedString() < $1.id.hexEncodedString() }

        #expect(try await stored([Filter(kinds: [.textNote], limit: 1)]) == [byID[0]])
        #expect(try await stored([Filter(kinds: [.textNote], limit: 3)]) == byID + [first])
        #expect(try await stored([Filter(kinds: [.textNote], limit: 0)]).isEmpty)
        #expect(
            try await stored([Filter(kinds: [.textNote], limit: 1), Filter(kinds: [.reaction], limit: 1)])
                == [byID[0], reaction]
        )
    }

    @Test func aFilterGetsAtMost500StoredEventsByDefaultAsRelaysCommonlyCapALimit() async throws {
        for second in 0...500 {
            _ = await publish(try event("note \(second)", after: second))
        }

        let unlimited = try await stored([Filter()])
        let overTheCap = try await stored([Filter(limit: 1000)])

        #expect(unlimited.count == 500)
        #expect(unlimited.first?.content == "note 500")
        #expect(unlimited.last?.content == "note 1")
        #expect(overTheCap == unlimited)
    }

    @Test func aFilterGetsNoMoreThanTheRelaysCapTheNewest() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, maximumLimit: 2)
        let notes = try (0..<3).map { try event("note \($0)", after: $0) }
        for note in notes {
            _ = await relay.publish(note, plan: PublishPlan())
        }

        for filter in [Filter(limit: 5), Filter()] {
            var stored: [Event] = []
            for await update in try await relay.subscribe(to: [filter]) {
                guard case .event(let event, _) = update else { break }
                stored.append(event)
            }
            #expect(stored == [notes[2], notes[1]])
        }
    }

    @Test func aSubscriptionGetsNewEventsThatMatchAfterTheEnd() async throws {
        let service: any RelayService = relay
        var updates = try await service
            .subscribe(to: [Filter(kinds: [.textNote])], on: [relayURL], id: "notes", resume: nil)
            .makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)

        _ = await publish(try event("+", kind: .reaction))
        let note = try event()
        _ = await publish(note)

        #expect(await updates.next() == .event(note, relay: relayURL))
    }

    @Test func unsubscribingEndsTheSubscription() async throws {
        let service: any RelayService = relay
        let subscription = try await service.subscribe(to: [Filter()], on: nil, id: "all", resume: nil)
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)

        await service.unsubscribe(subscription)

        #expect(await updates.next() == nil)
    }

    @Test func aNewSubscriptionWithTheSameIDReplacesTheOld() async throws {
        let service: any RelayService = relay
        let old = try await service.subscribe(to: [Filter()], on: nil, id: "all", resume: nil)
        let new = try await service.subscribe(to: [Filter()], on: nil, id: "all", resume: nil)
        var oldUpdates = old.makeAsyncIterator()
        #expect(await oldUpdates.next() == .endOfStoredEvents)
        #expect(await oldUpdates.next() == nil)

        await service.unsubscribe(old)
        var newUpdates = new.makeAsyncIterator()
        #expect(await newUpdates.next() == .endOfStoredEvents)
        let note = try event()
        _ = await publish(note)
        #expect(await newUpdates.next() == .event(note, relay: relayURL))
    }

    @Test func aSubscriptionOnOtherRelaysEndsAtOnce() async throws {
        _ = await publish(try event())
        let service: any RelayService = relay

        let updates = try await service.subscribe(to: [Filter()], on: [otherRelayURL], id: nil, resume: nil)

        var received: [SubscriptionUpdate] = []
        for await update in updates {
            received.append(update)
        }
        #expect(received == [.endOfStoredEvents])
    }

    @Test func anUnusableSubscriptionIDIsRefused() async {
        let service: any RelayService = relay
        await #expect(throws: NostrError.invalidSubscriptionID) {
            try await service.subscribe(to: [Filter()], on: nil, id: String(repeating: "x", count: 65), resume: nil)
        }
    }

    // MARK: Reachability

    @Test func anUnreachableRelayIsNotConnectedTakesNothingAndServesNothing() async throws {
        let note = try event()
        _ = await publish(note)
        let service: any RelayService = relay
        #expect(await service.connectedRelays() == [relayURL])

        await relay.setReachable(false)

        #expect(await service.connectedRelays() == [])
        let result = await service.publish(try event("later"), plan: PublishPlan())
        #expect(result.outcomes == [relayURL: .failed(.connectionFailed(.cannotConnectToHost))])
        #expect(result.verdict == .retry(after: nil))
        #expect(await relay.receivedEvents == [note])
        #expect(try await storedUpdates([Filter()]) == [.endOfStoredEvents])

        await relay.setReachable(true)
        #expect(try await stored() == [note])
    }
}
