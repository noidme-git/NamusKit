import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a save waits for before it writes the person's list: every relay's copy, however long it takes, and the newest
/// version opened, so it never writes over what it hasn't read; and what it's built on: the newest version, whenever
/// the list took the snapshot it saves.
extension NostrBlockListStoreTests {
    @Test("A list saved before the relay's copy waits for it past the pool's time limit, and goes out built on it")
    func aSaveWaitsForEveryCopy() async throws {
        // The pool's own time limit for the relays' copies has passed at once: it isn't taken for the relay's copy.
        let harness = Harness(pool: RelayPool.Configuration(storedEventsTimeout: .zero))
        let changes = harness.store.remoteChanges()
        let started = try await harness.started()

        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))
        #expect(ReportHarness.eventCount(on: started.socket) == 0)

        let copy = try await Harness.list(
            public: [.other(Harness.petname)], private: [.word("spoiler"), .other(Harness.noteWithRelay)]
        )
        started.socket.answer(started.subscription, with: [copy])
        var iterator = changes.makeAsyncIterator()
        let change = try #require(await iterator.next())
        #expect(Array(change.items.keys) == [.word("spoiler")])
        let event = try await ReportHarness.nextEvent(on: started.socket)
        started.socket.deliver(ReportHarness.accepted(event))
        try #require(await harness.hasEveryCopy())

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.other(Harness.petname)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(ReportHarness.eventCount(on: started.socket) == 1)
    }

    @Test("A relay that leaves the pool before it sends its copy holds nothing back: the list goes to those that sent")
    func aRelayThatLeavesThePoolHoldsNothingBack() async throws {
        let harness = Harness()
        let otherServer = ScriptedServer()
        await harness.relay.pool.add(RelayHarness.relay(url: Samples.otherRelayURL, playedBy: otherServer))
        let started = try await harness.started()
        let other = try await otherServer.nextSocket()
        other.accept()
        _ = try await harness.relay.nextRequest(on: other)

        // One relay sends its copy, the other doesn't answer: the list waits on the device.
        started.socket.answer(started.subscription, with: [])
        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))

        // The app removes the relay that doesn't answer: the list goes to the one that sent its copy.
        await harness.relay.pool.remove(Samples.otherRelayURL)
        let event = try await ReportHarness.nextEvent(on: started.socket)
        started.socket.deliver(ReportHarness.accepted(event))
        try #require(await harness.hasEveryCopy())

        #expect(try await Harness.opened(event).privateItems == [.word("plot")])
    }

    @Test("A save the list took before it merged a newer version goes out built on it: what it changed stays")
    func aSaveTakenBeforeTheMergeIsBuiltOnTheNewerVersion() async throws {
        let harness = Harness()
        let first = try await Harness.list(private: [.word("spoiler"), .word("plot")], age: 120)
        let (started, _) = try await harness.started(answering: [first])
        var changes = harness.store.remoteChanges().makeAsyncIterator()

        // Another device's newer version unblocks the plot and blocks cars; it opens, and comes in as a change.
        let newer = try await Harness.list(private: [.word("spoiler"), .topic("cars")], age: 60)
        started.socket.deliver(.event(subscriptionID: started.subscription, newer))
        let change = try #require(await changes.next())
        try #require(change.removals[.word("plot")] == newer.createdAt)

        // The list saves a new block before it merges that change: its snapshot still blocks the plot, as it did.
        let mergedBefore = first.createdAt
        let blockedNow = Samples.now.addingTimeInterval(-30)
        let taken = BlockList.Snapshot(
            items: [.word("spoiler"): mergedBefore, .word("plot"): mergedBefore, .word("lamp"): blockedNow],
            updatedDate: blockedNow
        )
        let event = try await harness.save(taken, on: started.socket)

        let list = try await Harness.opened(event)
        #expect(list.publicItems.isEmpty)
        #expect(list.privateItems == [.word("spoiler"), .topic("cars"), .word("lamp")])
    }

    @Test("A save made while the store keeps a newer version as the relays' copy goes out built on it: its word stays")
    func aSaveWhileTheVersionIsKeptIsBuiltOnIt() async throws {
        // The disk holds the store's first write of the relays' copy, which it makes once it has opened a version.
        let files = GatedFileStore(holding: "relays.json")
        defer { files.open() }
        let harness = Harness(files: files)
        let (started, _) = try await harness.started(answering: [])

        // Another device's version blocks a word: the store hands that change out, then keeps the version, held.
        let version = try await Harness.list(private: [.word("spoiler")])
        started.socket.deliver(.event(subscriptionID: started.subscription, version))
        var held = files.held.makeAsyncIterator()
        await held.next()

        // The list saves a block it took before it merged that change, so its snapshot lacks the word.
        let saving = Task { try await harness.save(Harness.snapshot([.word("plot")]), on: started.socket) }
        try #require(await eventually { await harness.store.isPublishing })
        files.open()

        let list = try await Harness.opened(saving.value)
        #expect(list.privateItems == [.word("spoiler"), .word("plot")])
    }

    @Test("A version the signer can't open now holds the list back without asking the person, until it opens")
    func aVersionNotOpenedYetHoldsTheListBack() async throws {
        // A signer kept elsewhere doesn't answer in time when it's asked to open the list, twice.
        let harness = Harness(signer: FakeSigner(Harness.owner, answers: [.timeout, .timeout]))
        let changes = harness.store.remoteChanges()
        let copy = try await Harness.list(
            public: [.other(Harness.petname)], private: [.word("spoiler"), .other(Harness.noteWithRelay)]
        )
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [copy])
        try #require(await harness.hasEveryCopy())
        try #require(await harness.store.holdsUnreadableItems == false)

        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
        #expect(await harness.store.holdsUnreadableItems == false)

        // The next save opens it: it comes in, and the list goes out built on it.
        let event = try await harness.save(Harness.snapshot([.word("plot")]), on: started.socket)
        var iterator = changes.makeAsyncIterator()
        let change = try #require(await iterator.next())
        #expect(Array(change.items.keys) == [.word("spoiler")])

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.other(Harness.petname)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(await harness.store.holdsUnreadableItems == false)
    }

    @Test("A save while a newer version is being opened waits for it, and goes out built on it")
    func aSaveWaitsForTheNewerVersion() async throws {
        let clock = ManualClock()
        let harness = Harness(signer: FakeSigner(Harness.owner, delay: .seconds(1), clock: clock))
        let store = harness.store
        // The relay's copy holds nothing sealed, so it opens without asking the signer.
        let first = try await Harness.list(public: [.person(Samples.seller.publicKey)], age: 120)
        let (started, _) = try await harness.started(answering: [first])
        var changes = store.remoteChanges().makeAsyncIterator()

        // Another device's newer version, with items it sealed, which the signer takes a second to open.
        let newer = try await Harness.list(
            public: [.person(Samples.seller.publicKey)],
            private: [.word("spoiler"), .other(Harness.noteWithRelay)],
            age: 60
        )
        started.socket.deliver(.event(subscriptionID: started.subscription, newer))
        await clock.waitForSleepers(count: 1)
        // The list, which hasn't seen that version, saves a word meanwhile.
        let saved = Harness.snapshot([.person(Harness.friend), .word("plot")])
        let saving = Task { try await harness.save(saved, on: started.socket) }
        try #require(await eventually { await store.isPublishing })
        // The version opens, then the signer seals the list built on it, then signs it.
        for _ in 0..<3 {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(1))
        }
        let event = try await saving.value

        let change = try #require(await changes.next())
        #expect(change.items.keys.sorted { "\($0)" < "\($1)" } == [.person(Harness.friend), .word("spoiler")])
        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.person(Samples.seller.publicKey)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(event.createdAt > newer.createdAt)
    }
}
