import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// The withdraw steps a Nostr app gives its data wipe: a deletion (NIP-09) of what the person posted, sent to every
/// relay each post went to, and a request to vanish (NIP-62), sent only to the relays it names. Nothing on the device
/// is erased until the relays have them, and a wipe they held back sends the same requests when it resumes.
///
/// The relays are in memory, on the test's clock, and the person's signer is a fake that signs as their key does.
@Suite(.timeLimit(.minutes(1)))
struct NostrWipeStepsTests {
    let clock = ManualClock(startDate: fixedNow)
    /// Where the steps keep the requests they made until the relays have them.
    let journal = InMemoryKeyValueStore()
    /// Where the wipe keeps its note of the steps that haven't finished.
    let wipeJournal = InMemoryKeyValueStore()
    let erased = Erasures()

    /// The address of alice's listing of a bike.
    let bike = Event.Address(kind: .classifiedListing, author: alice.publicKey, identifier: "bike")!

    /// A wipe of `withdrawals`, then of alice's messages on the device, on the test's clock.
    func wipe(_ withdrawals: DataWipe.Step...) -> DataWipe {
        DataWipe(steps: [erased.step("messages")] + withdrawals, journal: wipeJournal, clock: clock)
    }

    /// The deletion step for `posted`, sent through `relays` and signed by `signer`.
    func deletion(
        of posted: [DeletionTarget: Set<URL>],
        relays: any RelayService,
        signer: any NostrSigner = FakeSigner(alice)
    ) -> DataWipe.Step {
        .nostrDeletion(of: { posted }, relays: relays, signer: signer, journal: journal, now: { [clock] in clock.date })
    }

    // MARK: Deletions

    @Test func aDeletionTakesDownWhatThePersonPostedBeforeAnythingIsErased() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        let listing = try makeEvent("A bike", kind: .classifiedListing, tags: [.identifier("bike")], at: clock.date)
        #expect(await relay.publish(listing, plan: PublishPlan()).verdict == .accepted)

        let report = await wipe(deletion(of: [.address(bike): [relayURL]], relays: relay)).run()

        #expect(report.succeeded == ["nostr.deletion", "messages"])
        #expect(erased.steps == ["messages"])
        let stored = await relay.storedEvents
        #expect(stored.contains(listing) == false)
        let request = try #require(stored.first)
        #expect(stored.count == 1)
        #expect(request.kind == .deletion)
        #expect(request.author == alice.publicKey)
        #expect(request.deletionTargets?.addresses == [bike])
        #expect(request.tags.contains(.kind(.classifiedListing)))
    }

    @Test func eachRelayIsSentADeletionOfWhatItTookAndNothingElse() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        let note = try makeEvent("alice's note", at: clock.date)
        let posted: [DeletionTarget: Set<URL>] = [
            .address(bike): [relayURL, otherRelayURL],
            .event(note.id, kind: .textNote): [relayURL]
        ]

        let report = await wipe(deletion(of: posted, relays: relays)).run()

        #expect(report.isComplete)
        let first = try #require(await relays[relayURL].receivedEvents.first)
        #expect(await relays[relayURL].receivedEvents.count == 1)
        #expect(first.deletionTargets?.ids == [note.id])
        #expect(first.deletionTargets?.addresses == [bike])
        #expect(first.tags.contains(.kind(.textNote)))
        #expect(first.tags.contains(.kind(.classifiedListing)))
        let second = try #require(await relays[otherRelayURL].receivedEvents.first)
        #expect(await relays[otherRelayURL].receivedEvents.count == 1)
        #expect(second.deletionTargets?.ids == [])
        #expect(second.deletionTargets?.addresses == [bike])
        #expect(second.tags.contains(.kind(.textNote)) == false)
    }

    // MARK: Relays that don't take it

    @Test func aRelayThatRefusesTheDeletionHoldsTheWipeBack() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date }, policy: { event in
            event.kind == .deletion ? RelayReason("blocked: alice may not delete") : nil
        })

        let report = await wipe(deletion(of: [.address(bike): [relayURL]], relays: relay)).run()

        let failure = try #require(report.failures.first)
        #expect(report.failures.count == 1)
        #expect(failure.stepID == "nostr.deletion")
        #expect(failure.phase == .withdraw)
        #expect(failure.error as? NostrError == .requestNotTaken(refusals: 1, retries: 0))
        #expect(report.succeeded.isEmpty)
        #expect(erased.steps.isEmpty)
        #expect(wipe().isPending)
    }

    @Test func anUnreachableRelayHoldsTheWipeBackAndTheRelaunchedAppSendsItTheSameDeletion() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        await relay.setReachable(false)
        let signer = FakeSigner(alice)

        let first = await wipe(deletion(of: [.address(bike): [relayURL]], relays: relay, signer: signer)).run()
        #expect(first.failures.map(\.stepID) == ["nostr.deletion"])
        #expect(first.failures.first?.error as? NostrError == .requestNotTaken(refusals: 0, retries: 1))
        #expect(erased.steps.isEmpty)

        // An hour later the app is opened again, with the relay back, and builds its wipe afresh.
        clock.advance(by: .seconds(60 * 60))
        await relay.setReachable(true)
        let relaunched = wipe(deletion(of: [.address(bike): [relayURL]], relays: relay, signer: signer))
        #expect(relaunched.isPending)
        let resumed = await relaunched.resume()

        #expect(resumed.succeeded == ["nostr.deletion", "messages"])
        #expect(erased.steps == ["messages"])
        let made = try #require(signedEvents(by: signer).first)
        #expect(signer.requests.count == 1)
        #expect(await relay.receivedEvents.map(\.id) == [made.id])
        #expect(made.createdAt == fixedNow)
    }

    @Test func aResumedWipeSendsTheSameDeletionOnlyToTheRelaysThatHaventTakenIt() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        await relays[otherRelayURL].setPolicy { _ in RelayReason("restricted: alice isn't a member") }
        let wipe = wipe(deletion(of: [.address(bike): [relayURL, otherRelayURL]], relays: relays))

        #expect(await wipe.run().isComplete == false)
        clock.advance(by: .seconds(60))
        await relays[otherRelayURL].setPolicy { _ in nil }
        let resumed = await wipe.resume()

        #expect(resumed.isComplete)
        let first = await relays[relayURL].receivedEvents
        let second = await relays[otherRelayURL].receivedEvents
        #expect(first.count == 1)
        #expect(second.count == 2)
        #expect(Set(second.map(\.id)) == Set(first.map(\.id)))
        #expect(journal.load("nostr.deletion.requests") == nil)
    }

    @Test func aDeletionPastItsTimeLimitHoldsTheWipeBackAndTheSameOneIsSentWhenItResumes() async throws {
        let unanswering = UnansweringRelays(clock: clock)
        let wipe = wipe(deletion(of: [.address(bike): [relayURL]], relays: unanswering))

        let running = Task { await wipe.run() }
        await clock.waitForSleepers(count: 2)        // the step's time limit, and the relay's wait for an answer
        clock.advance(by: .seconds(30))
        let report = await running.value

        #expect(report.failures.first?.error as? CoreError == .timedOut)
        #expect(erased.steps.isEmpty)
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        let resumed = await self.wipe(deletion(of: [.address(bike): [relayURL]], relays: relay)).resume()
        #expect(resumed.isComplete)
        let sent = try #require(unanswering.published.first)
        #expect(await relay.receivedEvents.map(\.id) == [sent.id])
    }

    @Test func aDeletionTooOldForTheRelayIsMadeAgainWithTheDateNow() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        await relay.setReachable(false)
        let signer = FakeSigner(alice)
        let wipe = wipe(deletion(of: [.address(bike): [relayURL]], relays: relay, signer: signer))
        #expect(await wipe.run().isComplete == false)

        // Four days later the relay is back, and takes nothing dated more than three days before its present.
        clock.advance(by: .seconds(4 * 24 * 60 * 60))
        await relay.setReachable(true)
        await relay.setPolicy { [clock] event in
            event.createdAt < clock.date.addingTimeInterval(-3 * 24 * 60 * 60)
                ? RelayReason("invalid: created_at too old [dates.past]") : nil
        }
        let resumed = await wipe.resume()

        #expect(resumed.succeeded == ["nostr.deletion", "messages"])
        let made = signedEvents(by: signer)
        #expect(made.map(\.createdAt) == [fixedNow, clock.date])
        #expect(await relay.receivedEvents.map(\.id) == made.map(\.id))
        let taken = try #require(await relay.storedEvents.first)
        #expect(taken.deletionTargets?.addresses == [bike])
    }

    @Test func aDeletionKeptFromAWipeThatErasedAnywayIsNeverSentForTheNextOne() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        await relay.setReachable(false)
        let skipped = await wipe(deletion(of: [.address(bike): [relayURL]], relays: relay))
            .run(withdrawing: .skipFailed)
        #expect(skipped.skippedWithdrawals == ["nostr.deletion"])

        // Later, with the relay back, the person posts again under a new key and wipes again.
        clock.advance(by: .seconds(60 * 60))
        await relay.setReachable(true)
        let car = try #require(Event.Address(kind: .classifiedListing, author: bob.publicKey, identifier: "car"))
        let report = await wipe(deletion(of: [.address(car): [relayURL]], relays: relay, signer: FakeSigner(bob))).run()

        #expect(report.isComplete)
        let sent = try #require(await relay.receivedEvents.first)
        #expect(await relay.receivedEvents.count == 1)
        #expect(sent.author == bob.publicKey)
        #expect(sent.deletionTargets?.addresses == [car])
    }

    // MARK: Requests to vanish

    /// The request to vanish from `scope`, sent through `relays` and signed by alice.
    func vanish(from scope: VanishScope, relays: any RelayService) -> DataWipe.Step {
        .requestToVanish(
            from: scope, relays: relays, signer: FakeSigner(alice), journal: journal, now: { [clock] in clock.date }
        )
    }

    @Test func aRequestToVanishGoesOnlyToTheRelaysItNamesAfterTheDeletions() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        let deletion = deletion(of: [.address(bike): [relayURL, otherRelayURL]], relays: relays)

        let report = await wipe(deletion, vanish(from: .relays([relayURL]), relays: relays)).run()

        #expect(report.succeeded == ["nostr.deletion", "nostr.vanish", "messages"])
        #expect(await relays[relayURL].receivedEvents.map(\.kind) == [.deletion, .requestToVanish])
        #expect(await relays[otherRelayURL].receivedEvents.map(\.kind) == [.deletion])
        let request = try #require(await relays[relayURL].receivedEvents.last)
        #expect(request.author == alice.publicKey)
        #expect(request.tags == [Event.Tag("relay", [relayURL.absoluteString])])
    }

    @Test func aRequestToVanishEverywhereGoesToEveryRelay() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })

        let report = await wipe(vanish(from: .everywhere, relays: relays)).run()

        #expect(report.succeeded == ["nostr.vanish", "messages"])
        for url in [relayURL, otherRelayURL] {
            let request = try #require(await relays[url].receivedEvents.first)
            #expect(await relays[url].receivedEvents.count == 1)
            #expect(request.kind == .requestToVanish)
            #expect(request.tags == [Event.Tag("relay", ["ALL_RELAYS"])])
        }
    }

    @Test func aRequestToVanishARelayCantTakeHoldsTheWipeBackAndTheSameOneIsSentWhenItResumes() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        await relays[otherRelayURL].setReachable(false)
        let wipe = wipe(vanish(from: .everywhere, relays: relays))

        let first = await wipe.run()
        #expect(first.failures.first?.error as? NostrError == .requestNotTaken(refusals: 0, retries: 1))
        #expect(erased.steps.isEmpty)
        clock.advance(by: .seconds(60))
        await relays[otherRelayURL].setReachable(true)
        let resumed = await wipe.resume()

        #expect(resumed.succeeded == ["nostr.vanish", "messages"])
        let sent = await relays[relayURL].receivedEvents + relays[otherRelayURL].receivedEvents
        #expect(sent.count == 3)
        #expect(Set(sent.map(\.id)).count == 1)
    }

    /// The events `signer` was asked to sign, in order.
    func signedEvents(by signer: FakeSigner) -> [UnsignedEvent] {
        signer.requests.compactMap { request in
            guard case .sign(let event) = request else { return nil }
            return event
        }
    }
}

// MARK: - Fixtures

/// The steps a wipe erased the device with, in the order they ran.
final class Erasures: Sendable {
    private let ran = Mutex<[String]>([])

    /// The IDs of the erase steps that ran.
    var steps: [String] {
        ran.withLock { $0 }
    }

    /// An erase step that records its ID when it runs.
    func step(_ id: String) -> DataWipe.Step {
        DataWipe.Step(id) { self.ran.withLock { $0.append(id) } }
    }
}

/// Several in-memory relays behind one ``RelayService``, as a pool's relays are: a publish goes to each relay its plan
/// names, or to every one, and its verdict is the plan's on their answers, as far as these tests need it: accepted when
/// the relays it needs accepted it, and otherwise the first of their other verdicts.
struct InMemoryRelays: RelayService {
    let relays: [InMemoryRelay]

    init(_ urls: [URL], now: @escaping @Sendable () -> Date) {
        relays = urls.map { InMemoryRelay(url: $0, now: now) }
    }

    /// The relay at `url`.
    subscript(url: URL) -> InMemoryRelay {
        relays.first { $0.url == url }!
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let needed = plan.acceptance.relays
        let chosen = relays.filter { (plan.relays?.contains($0.url) ?? true) || needed.contains($0.url) }
        var outcomes: [URL: PublishOutcome] = [:]
        var verdicts: [PublishVerdict] = []
        for relay in chosen {
            let result = await relay.publish(event, plan: PublishPlan(relays: [relay.url], heldAnswer: plan.heldAnswer))
            outcomes.merge(result.outcomes) { first, _ in first }
            verdicts.append(result.verdict)
        }
        let missing = needed.subtracting(chosen.map(\.url))
        let isAnyOneEnough = plan.acceptance == .anyOne
        let verdict: PublishVerdict = if chosen.isEmpty || !missing.isEmpty {
            .retry(after: nil)
        } else if isAnyOneEnough ? verdicts.contains(.accepted) : verdicts.allSatisfy({ $0 == .accepted }) {
            .accepted
        } else {
            verdicts.first { $0 != .accepted } ?? .retry(after: nil)
        }
        return PublishResult(eventID: event.id, outcomes: outcomes, verdict: verdict)
    }

    func subscribe(to filters: [Filter], on urls: Set<URL>?, id: String?) async throws(NostrError) -> Subscription {
        try await relays[0].subscribe(to: filters, on: urls, id: id)
    }

    func unsubscribe(_ subscription: Subscription) async {
        for relay in relays {
            await relay.unsubscribe(subscription)
        }
    }

    func connectedRelays() async -> Set<URL> {
        var connected: Set<URL> = []
        for relay in relays {
            connected.formUnion(await relay.connectedRelays())
        }
        return connected
    }
}

/// Relays that never answer a publish: each waits on the test's clock until the step that sent it is cancelled.
final class UnansweringRelays: RelayService {
    private let clock: ManualClock
    private let sent = Mutex<[Event]>([])

    init(clock: ManualClock) {
        self.clock = clock
    }

    /// The events sent, in order.
    var published: [Event] {
        sent.withLock { $0 }
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        sent.withLock { $0.append(event) }
        try? await clock.sleep(for: .seconds(60 * 60))
        return PublishResult(eventID: event.id, outcomes: [:], verdict: .retry(after: nil))
    }

    func subscribe(to filters: [Filter], on urls: Set<URL>?, id: String?) async throws(NostrError) -> Subscription {
        try await InMemoryRelay(url: relayURL).subscribe(to: filters, on: urls, id: id)
    }

    func unsubscribe(_ subscription: Subscription) async {}

    func connectedRelays() async -> Set<URL> {
        []
    }
}
