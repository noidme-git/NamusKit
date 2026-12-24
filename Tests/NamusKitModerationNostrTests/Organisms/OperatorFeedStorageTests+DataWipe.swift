import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// A data wipe of the operator feed: its step stops the feed, forgets what it holds, and removes its directory, with
/// the catalogue's copy kept beside its file.
extension OperatorFeedStorageTests {
    @Test("A data wipe removes the deny list, the labels and the catalogue's copy kept beside them: nothing remains")
    func dataWipeLeavesNothing() async throws {
        let store = InMemoryFileStore()
        let catalogue = CatalogueHarness(store: store)
        let catalogueSocket = try await catalogue.relay.open()
        _ = try await catalogue.load(answering: [try CatalogueHarness.copy()], on: catalogueSocket)
        let harness = FeedHarness(store: store)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        let following = try await harness.relay.nextRequest(on: started.socket)
        started.socket.answer(following.id, with: [
            try FeedHarness.label(["warning"], on: [.address(Samples.bicycle)]),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 30)
        ])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .labels(Samples.contentID(Samples.bicycle)))
        #expect(await iterator.next() == .denyList)
        #expect(try store.contentsOfDirectory(at: "operator-feed") == ["deny-list", "report-catalogue.json"])

        let report = await Self.wipe(harness.feed)

        #expect(report.isComplete)
        #expect(try store.contentsOfDirectory(at: "").isEmpty)
        #expect(await harness.feed.denyList == DenyList())
        #expect(await harness.feed.labels(for: bicycle).isEmpty)
        #expect(await iterator.next() == .labels(Samples.contentID(Samples.bicycle)))
        #expect(await iterator.next() == .denyList)
        #expect(await FeedHarness(store: store).feed.denyList == DenyList())
    }

    @Test("A data wipe stops the feed; started again, it reads the operator's removals from the first")
    func dataWipeStopsTheFeed() async throws {
        let harness = FeedHarness()
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        started.socket.answer(started.id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.lamp)])])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)

        _ = await Self.wipe(harness.feed)
        let closed = try await harness.relay.nextClose(on: started.socket)
        await harness.feed.start()
        let (_, filters) = try await harness.relay.nextRequest(on: started.socket)

        #expect(closed == started.id)
        #expect(filters == [FeedHarness.removals])
    }

    @Test("After a data wipe, a full page in a second a catch-up read whole before it asks for the page before")
    func dataWipeForgetsWhatACatchUpReadWhole() async throws {
        let harness = FeedHarness(pageSize: 2)
        var changes = await harness.feed.updates().makeAsyncIterator()
        let started = try await harness.started()
        let socket = started.socket
        // A catch-up reads its one removal: the second of it was read whole, before the wipe.
        socket.answer(started.id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 60)])
        #expect(await changes.next() == .denyList)

        _ = await Self.wipe(harness.feed)
        await harness.feed.start()
        let restarted = try await harness.relay.nextRequest(on: socket)
        socket.answer(restarted.id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 60),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 60)
        ])

        // Nothing read before the wipe counts: that second is read whole again, past the two removals of it.
        #expect(try await harness.relay.nextRequest(on: socket).filters == [
            FeedHarness.removals(until: Samples.now.addingTimeInterval(-60), limit: 4)
        ])
    }

    @Test("When the store can't remove the feed's file, the wipe stays pending, and its resume removes it")
    func dataWipeFailureStaysPending() async throws {
        let store = FaultInjectingFileStore()
        let harness = FeedHarness(store: store)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        started.socket.answer(started.id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.lamp)])])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)
        store.fail([.remove], with: CoreError.deviceLocked)
        var registry = Registry()
        harness.feed.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore())

        let report = await wipe.run()

        #expect(report.failures.map(\.stepID) == ["moderation-nostr.feed"])
        #expect(wipe.isPending)
        #expect(await harness.feed.denyList == DenyList())
        store.stopFailing()
        #expect(await wipe.resume().isComplete)
        #expect(try store.contentsOfDirectory(at: "").isEmpty)
    }

    /// Runs a data wipe of `feed`'s step alone, and gives its report.
    static func wipe(_ feed: OperatorFeed) async -> DataWipe.Report {
        var registry = Registry()
        feed.register(into: &registry)
        return await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run()
    }
}
