import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// The block list and reports on the pool an app gets by default, which keeps its relays' health under the standard
/// policy, its relays pacing their writes as standard: a relay that rests still holds the list back until it sends its
/// copy, and a relay's write pause holds back a list saved, or a report filed, during it. A report is rate-limited as
/// the pool reads its result: with the wait a relay asks for, or until a pause ends, and never for a relay that rests.
@Suite(.timeLimit(.minutes(1)))
struct DefaultPoolTests {
    typealias Harness = BlockStoreHarness

    /// A relay that takes no more for now.
    static let slowDown: @Sendable (Event) -> RelayMessage = {
        ReportHarness.answer($0, isAccepted: false, "rate-limited: slow down")
    }

    /// A relay that takes no more for three seconds.
    static let slowDownForThreeSeconds: @Sendable (Event) -> RelayMessage = {
        ReportHarness.answer($0, isAccepted: false, "rate-limited: slow down [rate.network retry=3]")
    }

    /// A relay that serves only its members, which pauses the pool's writes to it for 15 minutes.
    static let membersOnly: @Sendable (Event) -> RelayMessage = {
        ReportHarness.answer($0, isAccepted: false, "restricted: members only")
    }

    /// A relay that won't take the event, however often it's sent.
    static let invalid: @Sendable (Event) -> RelayMessage = {
        ReportHarness.answer($0, isAccepted: false, "invalid: not a report it takes")
    }

    /// Rests the relay at `resting` in `pool`, as its health does after three writes in a row that relay fails with
    /// `error:`, on `sockets[1]`, while the relay on `sockets[0]` takes each.
    func rest(_ resting: URL, of pool: RelayPool, on sockets: [ScriptedSocket]) async throws {
        for note in ["one", "two", "three"] {
            let unsigned = UnsignedEvent(
                author: Samples.stranger.publicKey, kind: .textNote, tags: [], content: note, createdAt: Samples.now
            )
            let event = try unsigned.signed(with: Samples.stranger)
            let publishing = Task { await pool.publish(event, plan: PublishPlan()) }
            for (socket, answer) in zip(sockets, ["", "error: the disk is full"]) {
                let sent = try await ReportHarness.nextEvent(on: socket)
                socket.deliver(ReportHarness.answer(sent, isAccepted: answer.isEmpty, answer))
            }
            _ = await publishing.value
        }
        let health = try #require(pool.health)
        #expect(await health.state(of: resting).restingUntil != nil)
    }

    // MARK: The block list

    @Test("A relay the pool rests holds the list back until it sends its copy, and the list goes out built on it")
    func aRestingRelayHoldsTheListBackUntilItsCopyComes() async throws {
        let harness = Harness(relays: [Samples.relayURL, Samples.otherRelayURL], setup: .standard)
        let sockets = try await harness.relay.openEach()
        try await rest(Samples.otherRelayURL, of: harness.relay.pool, on: sockets)
        let changes = harness.store.remoteChanges()
        _ = try await harness.store.load()
        let first = try await harness.relay.nextRequest(on: sockets[0])
        let second = try await harness.relay.nextRequest(on: sockets[1])

        // The relay awake holds no list; the resting one hasn't answered yet.
        sockets[0].answer(first.id, with: [])
        await settle()
        let sentBefore = sockets.map(ReportHarness.eventCount(on:))
        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))
        #expect(sockets.map(ReportHarness.eventCount(on:)) == sentBefore)

        // The resting relay holds a version another device wrote: it comes in, and the list saved goes out built on it.
        let copy = try await Harness.list(private: [.word("spoiler")])
        sockets[1].answer(second.id, with: [copy])
        var iterator = changes.makeAsyncIterator()
        let change = try #require(await iterator.next())
        #expect(Array(change.items.keys) == [.word("spoiler")])
        let event = try await ReportHarness.nextEvent(on: sockets[0])
        sockets[0].deliver(ReportHarness.accepted(event))
        try #require(await harness.hasEveryCopy())

        #expect(Set(try await Harness.opened(event).privateItems) == [.word("spoiler"), .word("plot")])
        #expect(event.createdAt > copy.createdAt)
    }

    @Test("A list saved while the pool pauses writes to the relay waits, and goes with the first save after the pause")
    func aListSavedDuringAPauseGoesWithTheFirstSaveAfterIt() async throws {
        let harness = Harness(setup: .standard)
        let (started, _) = try await harness.started(answering: [])
        _ = try await harness.save(Harness.snapshot([.word("spoiler")]), on: started.socket, answering: Self.slowDown)

        // The refusal pauses the pool's writes to the relay for a minute.
        let saved = Harness.snapshot([.word("spoiler"), .topic("cars")])
        try #require(await harness.saveSendingNothing(saved))
        #expect(ReportHarness.eventCount(on: started.socket) == 1)
        #expect(try await Harness(files: harness.files).store.load() == saved)

        // The pause ends, and so does the relay's own hold on its writes.
        harness.relay.poolClock.advance(by: .seconds(60))
        harness.relay.relayClock.advance(by: .seconds(60))
        let next = Harness.snapshot([.word("spoiler"), .topic("cars"), .word("plot")])
        let event = try await harness.save(next, on: started.socket)

        #expect(Set(try await Harness.opened(event).privateItems) == [.word("spoiler"), .topic("cars"), .word("plot")])
        #expect(ReportHarness.eventCount(on: started.socket) == 2)
    }

    // MARK: Reports

    @Test("A report filed while the pool pauses writes to the operator's relay waits as rate-limited, for the pause")
    func aReportFiledDuringAPauseWaitsForIt() async throws {
        let harness = ReportHarness(setup: .standard)
        let sockets = try await harness.open()
        let refused = try await harness.file(try ReportHarness.report(), on: sockets, answering: [Self.slowDown])
        try #require(refused.outcome == .failure(.rateLimited(retryAfter: nil)))

        let paused = try await harness.file(try ReportHarness.report(id: "report-2"), on: sockets, answering: [])

        #expect(paused.outcome == .failure(.rateLimited(retryAfter: .seconds(60))))
        #expect(ReportHarness.eventCount(on: sockets.operatorRelay) == 1)
    }

    @Test("A public report waits the wait a relay asks for, not the pause the pool keeps on another relay's writes")
    func aPublicReportWaitsTheWaitARelayAsksFor() async throws {
        let harness = ReportHarness(delivery: .publicly, setup: .standard)
        let sockets = try await harness.open()
        let first = try await harness.file(try ReportHarness.report(), on: sockets, answers: [
            (sockets.operatorRelay, ReportHarness.accepted), (sockets.publicRelay, Self.membersOnly)
        ])
        try #require(try first.update().state == .sent)

        // The public relay's writes are paused for 15 minutes; the operator's relay asks for three seconds.
        let second = try await harness.file(try ReportHarness.report(id: "report-2"), on: sockets, answers: [
            (sockets.operatorRelay, Self.slowDownForThreeSeconds)
        ])

        #expect(second.outcome == .failure(.rateLimited(retryAfter: .seconds(3))))
        #expect(ReportHarness.eventCount(on: sockets.publicRelay) == 1)
    }

    @Test("A public report a relay refuses, beside a relay the pool rests, isn't rate-limited: it waits as unavailable")
    func aPublicReportBesideARestingRelayIsntRateLimited() async throws {
        let harness = ReportHarness(delivery: .publicly, setup: .standard)
        let sockets = try await harness.open()
        try await rest(ReportHarness.publicURL, of: harness.pool, on: [sockets.operatorRelay, sockets.publicRelay])

        let filing = try await harness.file(try ReportHarness.report(), on: sockets, answers: [
            (sockets.operatorRelay, Self.invalid)
        ])

        #expect(filing.outcome == .failure(.unavailable))
        #expect(ReportHarness.eventCount(on: sockets.publicRelay) == 3)
    }
}
