import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// The withdraw steps a Nostr app gives its data wipe: a deletion (NIP-09) of what the person posted, sent to every
/// relay each post went to, and a request to vanish (NIP-62), sent only to the relays it names. Nothing on the device is
/// erased until the relays have them, and a wipe they held back sends the same requests when it resumes.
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
