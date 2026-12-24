import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import Testing

/// The operator feed's deny list: every removal joins it, it's announced once it's kept, and it and the date the feed
/// has read removals up to survive a relaunch, in a versioned file.
@Suite(.timeLimit(.minutes(1)))
struct OperatorFeedStorageTests {
    /// The feed's file in its default directory.
    static let path = "operator-feed/deny-list"

    @Test("A removal reaches the deny list, and the stream says so")
    func removalReachesTheDenyList() async throws {
        let harness = FeedHarness()
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id

        socket.answer(id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)])])

        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)
        let denyList = await harness.feed.denyList
        #expect(denyList.subjects == [Samples.contentID(Samples.bicycle)])
        #expect(denyList.people.isEmpty)
        #expect(denyList.updatedDate == Samples.now.addingTimeInterval(-60))
    }

    @Test("A removal of a person alone denies the person; one that names an item beside its owner denies the item")
    func removalOfAPerson() async throws {
        let harness = FeedHarness()
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id

        socket.answer(id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp), .person(Samples.seller.publicKey)]),
            try FeedHarness.label(["removed"], on: [.person(Samples.stranger.publicKey)], age: 30)
        ])

        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)
        let denyList = await harness.feed.denyList
        #expect(denyList.subjects == [Samples.contentID(Samples.lamp)])
        #expect(denyList.people == [FeedHarness.person(Samples.stranger)])
    }

    @Test("A followed subject's removal is a label on it too")
    func followedRemovalIsALabel() async throws {
        let harness = FeedHarness()
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id
        let bicycle = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)
        await harness.feed.follow([bicycle])
        _ = try await harness.relay.nextRequest(on: socket)

        socket.answer(id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)])])

        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .labels(Samples.contentID(Samples.bicycle)))
        #expect(await iterator.next() == .denyList)
        #expect(await harness.feed.labels(for: bicycle).map(\.value) == ["removed"])
    }

    @Test("The deny list, and the date removals were read up to, survive a relaunch")
    func cursorSurvivesARelaunch() async throws {
        let store = InMemoryFileStore()
        let first = FeedHarness(store: store)
        let changes = await first.feed.updates()
        let started = try await first.started()
        let socket = started.socket
        let id = started.id
        socket.answer(id, with: [
            try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 600),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 60)
        ])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)
        await first.feed.stop()
        await first.relay.pool.stop()

        let later = FeedHarness(store: store)
        let denyList = await later.feed.denyList
        let filters = try await later.started().filters

        #expect(denyList.subjects == [Samples.contentID(Samples.bicycle), Samples.contentID(Samples.lamp)])
        var removals = FeedHarness.removals
        removals.since = Samples.now.addingTimeInterval(-60)
        #expect(filters == [removals])
    }

    @Test("A removal dated ahead of now moves the date removals were read up to only as far as now")
    func cursorStopsAtNow() async throws {
        let store = InMemoryFileStore()
        let first = FeedHarness(store: store)
        let changes = await first.feed.updates()
        let started = try await first.started()
        let socket = started.socket
        let id = started.id
        socket.answer(id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: -600)])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)
        await first.feed.stop()
        await first.relay.pool.stop()

        let later = FeedHarness(store: store)
        let filters = try await later.started().filters

        var removals = FeedHarness.removals
        removals.since = Samples.now
        #expect(filters == [removals])
    }

    @Test("A removal that comes once the feed has caught up joins the deny list, and leaves the date to a catch-up")
    func liveRemovalLeavesTheDate() async throws {
        let store = InMemoryFileStore()
        let harness = FeedHarness(pageSize: 2, store: store)
        var changes = await harness.feed.updates().makeAsyncIterator()
        let started = try await harness.started()
        let socket = started.socket

        // Caught up on an empty page; then two removals come as new, as a relay's answer to the request sent again on
        // a new socket does, the page's limit leaving out any older ones.
        socket.answer(started.id, with: [])
        socket.deliver(.event(
            subscriptionID: started.id, try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)], age: 60)
        ))
        socket.deliver(.event(
            subscriptionID: started.id, try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 120)
        ))
        #expect(await changes.next() == .denyList)
        #expect(await changes.next() == .denyList)

        #expect(await harness.feed.denyList.subjects == Set([Samples.bicycle, Samples.lamp].map(Samples.contentID)))
        #expect(try await Self.relaunchedRequest(over: store) == [FeedHarness.removals(limit: 2)])
    }

    @Test("A file a newer version wrote is left as it is, and the feed starts with nothing")
    func newerFileLeftAlone() async throws {
        let store = InMemoryFileStore()
        let newer = Data([2]) + Data(#"{"subjects":[]}"#.utf8)
        try store.save(newer, to: Self.path)
        let harness = FeedHarness(store: store)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id
        let filters = started.filters

        socket.answer(id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)])])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)

        #expect(filters == [FeedHarness.removals])
        #expect(try store.load(Self.path) == newer)
    }

    @Test("A file of this version that doesn't hold a deny list is replaced, starting from nothing")
    func damagedFileReplaced() async throws {
        let store = InMemoryFileStore()
        try store.save(Data([1]) + Data("not a deny list".utf8), to: Self.path)
        let harness = FeedHarness(store: store)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let socket = started.socket
        let id = started.id
        let filters = started.filters
        #expect(filters == [FeedHarness.removals])

        socket.answer(id, with: [try FeedHarness.label(["removed"], on: [.address(Samples.bicycle)])])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)

        let relaunched = FeedHarness(store: store)
        #expect(await relaunched.feed.denyList.subjects == [Samples.contentID(Samples.bicycle)])
    }
}
