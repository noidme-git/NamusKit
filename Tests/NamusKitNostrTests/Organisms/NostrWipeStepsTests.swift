import Foundation
@testable import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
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

    @Test func aPostNoDeletionOfThePersonsMayNameIsLeftOutAndTheRestIsTakenDown() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        let earlierDeletion = try makeEvent(kind: .deletion, tags: [.address(bike), .kind(.classifiedListing)])
        let bobsCar = try #require(Event.Address(kind: .classifiedListing, author: bob.publicKey, identifier: "car"))
        let posted: [DeletionTarget: Set<URL>] = [
            .address(bike): [relayURL],
            .event(earlierDeletion.id, kind: .deletion): [relayURL, otherRelayURL],
            .address(bobsCar): [otherRelayURL]
        ]

        let report = await wipe(deletion(of: posted, relays: relays)).run()

        #expect(report.succeeded == ["nostr.deletion", "messages"])
        let sent = try #require(await relays[relayURL].receivedEvents.first)
        #expect(await relays[relayURL].receivedEvents.count == 1)
        #expect(sent.deletionTargets?.addresses == [bike])
        #expect(sent.deletionTargets?.ids == [])
        #expect(await relays[otherRelayURL].receivedEvents.isEmpty)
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

    @Test func aSignatureGotBeforeTheSignerStoppedIsKeptAndTheResumedWipeAsksOnlyForTheRest() async throws {
        let relays = InMemoryRelays([relayURL, otherRelayURL], now: { [clock] in clock.date })
        let note = try makeEvent("alice's note", at: clock.date)
        let posted: [DeletionTarget: Set<URL>] = [
            .address(bike): [relayURL],
            .event(note.id, kind: .textNote): [otherRelayURL]
        ]
        let signer = FakeSigner(alice, answers: [.correct, .refusal])
        let wipe = wipe(deletion(of: posted, relays: relays, signer: signer))

        let first = await wipe.run()
        #expect(first.failures.first?.error as? SignerError == .refused)
        #expect(erased.steps.isEmpty)
        clock.advance(by: .seconds(60))
        let resumed = await wipe.resume()

        #expect(resumed.succeeded == ["nostr.deletion", "messages"])
        #expect(signer.requests.count == 3)
        let firstSigned = try #require(signedEvents(by: signer).first)
        let sent = await relays[relayURL].receivedEvents + relays[otherRelayURL].receivedEvents
        #expect(sent.count == 2)
        #expect(sent.map(\.id).contains(firstSigned.id))
    }

    /// The step is run as the wipe runs it, so the test can wait for it to end after the wipe has left it behind.
    @Test func aStepTheWipeLeftBehindWritesNothingMoreToTheJournal() async throws {
        let relays = LateRelays()
        let step = deletion(of: [.address(bike): [relayURL]], relays: relays)

        let running = Task { try await step.action() }
        await relays.waitForPublish()
        #expect(journal.load("nostr.deletion.requests") != nil)
        running.cancel()
        journal.remove("nostr.deletion.requests")        // the wipe went on, and a finish step erased the journal
        relays.end()

        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(journal.load("nostr.deletion.requests") == nil)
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

    // MARK: A relay the pool has none for

    @Test func aRelayThePersonPostedToThatThePoolHasNoneForIsSentItsDeletionThroughOneMadeForIt() async throws {
        let dropped = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(
            makeRelay: { [relay = dropped.relay] _ in relay }, clock: clock, now: { [clock] in clock.date }
        )
        let wipe = wipe(deletion(of: [.address(bike): [otherRelayURL]], relays: pool))

        let running = Task { await wipe.run() }
        let socket = try await dropped.server.nextSocket()
        socket.accept()
        guard case .event(let request) = try await socket.nextClientMessage() else {
            Issue.record("The relay was sent something other than the deletion")
            return
        }
        socket.acknowledge(request)
        let report = await running.value

        #expect(report.succeeded == ["nostr.deletion", "messages"])
        #expect(request.kind == .deletion)
        #expect(request.deletionTargets?.addresses == [bike])
        #expect(dropped.relay.state == .closed(.stopped))
    }

    @Test func aRelayThePoolHasNoneForAndCantMakeHoldsTheWipeBack() async throws {
        let pool = RelayPool(clock: clock, now: { [clock] in clock.date })

        let report = await wipe(deletion(of: [.address(bike): [otherRelayURL]], relays: pool)).run()

        #expect(report.failures.first?.error as? NostrError == .requestNotTaken(refusals: 0, retries: 1))
        #expect(erased.steps.isEmpty)
    }

    /// The events `signer` was asked to sign, in order.
    func signedEvents(by signer: FakeSigner) -> [UnsignedEvent] {
        signer.requests.compactMap { request in
            guard case .sign(let event) = request else { return nil }
            return event
        }
    }
}
