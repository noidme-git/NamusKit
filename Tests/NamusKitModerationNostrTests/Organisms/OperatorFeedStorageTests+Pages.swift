import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import Testing

/// The date the feed has read removals up to moves only once it has read every removal since: page by page, as relays
/// send at most a filter's limit of stored events, and never on a request a relay closed before answering it whole.
extension OperatorFeedStorageTests {
    @Test("A full page of removals asks for the page before it, and the date waits for a page that comes back short")
    func removalsReadInPages() async throws {
        let store = InMemoryFileStore()
        let harness = FeedHarness(pageSize: 2, store: store)
        var changes = await harness.feed.updates().makeAsyncIterator()
        let started = try await harness.started()
        let socket = started.socket
        try #require(started.filters == [FeedHarness.removals(limit: 2)])

        socket.answer(started.id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 60),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 120)
        ])
        let older = try await harness.relay.nextRequest(on: socket).filters
        #expect(await changes.next() == .denyList)

        // Up to the page's oldest second again, with room past the one removal of that second the page held.
        #expect(older == [FeedHarness.removals(until: Samples.now.addingTimeInterval(-120), limit: 3)])
        #expect(try await Self.relaunchedRequest(over: store) == [FeedHarness.removals(limit: 2)])

        socket.answer(started.id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 120),
            try FeedHarness.label(["removed"], on: [.address(Samples.address("chair"))], age: 180)
        ])
        let following = try await harness.relay.nextRequest(on: socket).filters
        #expect(await changes.next() == .denyList)

        // Every removal is read: the date moves to the newest, and the feed follows what's new from it.
        #expect(following == [FeedHarness.removals(since: Samples.now.addingTimeInterval(-60), limit: 2)])
        #expect(try await Self.relaunchedRequest(over: store) == following)
        #expect(await harness.feed.denyList.subjects == Set(
            [Samples.bicycle, Samples.lamp, Samples.address("chair")].map(Samples.contentID)
        ))
    }

    @Test("A full page of removals made in the second the request reads from asks for no page before it")
    func fullPageAtTheDateEndsTheCatchUp() async throws {
        let harness = FeedHarness(pageSize: 2)
        var changes = await harness.feed.updates().makeAsyncIterator()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id
        let (bicycle, lamp) = (
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 60),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 60)
        )
        let chair = try FeedHarness.label(["removed"], on: [.address(Samples.address("chair"))], age: 60)
        let desk = try FeedHarness.label(["removed"], on: [.address(Samples.address("desk"))], age: 60)

        socket.answer(id, with: [bicycle, lamp])
        #expect(try await harness.relay.nextRequest(on: socket).filters == [
            FeedHarness.removals(until: Samples.now.addingTimeInterval(-60), limit: 4)
        ])
        #expect(await changes.next() == .denyList)
        socket.answer(id, with: [bicycle, lamp, chair])
        #expect(try await harness.relay.nextRequest(on: socket).filters == [
            FeedHarness.removals(since: Samples.now.addingTimeInterval(-60), limit: 2)
        ])
        #expect(await changes.next() == .denyList)

        // A full page again, all of the second the date sits in: that second was read whole to move the date there.
        socket.answer(id, with: [chair, desk])
        #expect(await changes.next() == .denyList)
        let bicycleSubject = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycleSubject])

        // The next request is the one following asks for, from the same date, not the page before.
        #expect(try await harness.relay.nextRequest(on: socket).filters == [
            FeedHarness.removals(since: Samples.now.addingTimeInterval(-60), limit: 2),
            FeedHarness.labels("a", [Samples.bicycle.tagValue])
        ])
    }

    @Test("A removal read before a relay closed the subscription is kept, and asking again reads from the same date")
    func cutShortRequestKeepsTheDate() async throws {
        let harness = FeedHarness()
        var changes = await harness.feed.updates().makeAsyncIterator()
        let started = try await harness.started()
        let socket = started.socket

        let removal = try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)])
        socket.deliver(.event(subscriptionID: started.id, removal))
        socket.deliver(.closed(subscriptionID: started.id, reason: RelayReason("error: shutting down")))
        #expect(await changes.next() == .denyList)
        let clock = harness.relay.clock
        #expect(await eventually { !clock.pendingWaits.isEmpty })
        clock.advance(by: clock.pendingWaits.max() ?? .zero)
        let again = try await harness.relay.nextRequest(on: socket).filters

        #expect(again == [FeedHarness.removals])
        #expect(await harness.feed.denyList.subjects == [Samples.contentID(Samples.bicycle)])
    }

    @Test("A relay that closes the subscription while another answers it whole holds the page, asked for after a wait")
    func oneRelayClosingAsksForTheSamePageAfterAWait() async throws {
        let harness = FeedHarness(relays: [Samples.relayURL, Samples.otherRelayURL], pageSize: 2)
        var changes = await harness.feed.updates().makeAsyncIterator()
        let sockets = try await harness.relay.openEach()
        let (closing, answering) = (sockets[0], sockets[1])
        await harness.feed.start()
        let (id, first) = try await harness.relay.nextRequest(on: answering)
        _ = try await harness.relay.nextRequest(on: closing)

        closing.deliver(.closed(subscriptionID: id, reason: RelayReason("restricted: not allowed")))
        answering.answer(id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 60),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 120)
        ])
        #expect(await changes.next() == .denyList)
        let clock = harness.relay.clock
        #expect(await eventually { !clock.pendingWaits.isEmpty })
        clock.advance(by: clock.pendingWaits.max() ?? .zero)
        let again = try await harness.relay.nextRequest(on: answering).filters

        // What came stands, but the request wasn't answered whole: the same page again, from the same date.
        #expect(first == [FeedHarness.removals(limit: 2)])
        #expect(again == first)
        #expect(await harness.feed.denyList.subjects == Set([Samples.bicycle, Samples.lamp].map(Samples.contentID)))
    }

    /// The first request of a feed relaunched over `store`, reading removals in pages of 2.
    static func relaunchedRequest(over store: InMemoryFileStore) async throws -> [Filter] {
        let relaunched = FeedHarness(pageSize: 2, store: store)
        let filters = try await relaunched.started().filters
        await relaunched.feed.stop()
        await relaunched.relay.pool.stop()
        return filters
    }
}
