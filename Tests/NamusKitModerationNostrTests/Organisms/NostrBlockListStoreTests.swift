import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// A block list kept as the person's mute list (NIP-51, kind 10000) on their relays, and on the device: people by
/// their keys, words, topics and notes go to the relays, sealed to the person's own key by default, and everything else
/// stays on the device; a newer version from another device comes in as a change the list merges.
@Suite(.timeLimit(.minutes(1)))
struct NostrBlockListStoreTests {
    typealias Harness = BlockStoreHarness

    @Test("It asks the relays for the person's newest mute list, and follows its newer versions")
    func itFollowsTheList() async throws {
        let harness = Harness()

        let started = try await harness.started()

        #expect(started.loaded == nil)
        #expect(started.filters == [Filter(authors: [Harness.owner.publicKey], kinds: [.muteList], limit: 1)])
    }

    @Test("A list saved goes to the relays sealed to the person, and another device reads it back")
    func aRoundTrip() async throws {
        let harness = Harness()
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [])
        let items: [BlockList.Item] = [.person(Harness.friend), .word("spoiler"), .topic("cars"), Harness.noteSubject]

        let event = try await harness.save(Harness.snapshot(items), on: started.socket)

        #expect(event.kind == .muteList)
        #expect(event.author == Harness.owner.publicKey)
        #expect(event.tags.isEmpty)
        #expect(event.createdAt == Samples.now)
        let list = try await Harness.opened(event)
        #expect(Set(list.privateItems) == [
            .person(Samples.seller.publicKey), .word("spoiler"), .topic("cars"), .event(Harness.note)
        ])

        let other = Harness()
        let changes = other.store.remoteChanges()
        let otherStarted = try await other.started()
        otherStarted.socket.answer(otherStarted.subscription, with: [event])
        var iterator = changes.makeAsyncIterator()
        let received = try #require(await iterator.next())

        #expect(received == BlockList.Snapshot(
            items: Dictionary(uniqueKeysWithValues: items.map { ($0, Samples.now) }),
            updatedDate: Samples.now
        ))
    }

    @Test("Items the relays can't hold stay on the device, and load from it")
    func unmappableItemsStayLocal() async throws {
        let files = InMemoryFileStore()
        let harness = Harness(files: files)
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [])
        let snapshot = Harness.snapshot([
            .person(Harness.keyless),
            .subject(.sample("listing-42")),
            .subject(Samples.contentID(Samples.bicycle)),
            .word("spoiler")
        ])

        let event = try await harness.save(snapshot, on: started.socket)

        #expect(try await Harness.opened(event).privateItems == [.word("spoiler")])
        let relaunched = Harness(files: files)
        #expect(try await relaunched.store.load() == snapshot)
    }

    @Test("Public lists keep their items in the tags, for any app to read")
    func publicItems() async throws {
        let harness = Harness(privacy: .public)
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [])

        let event = try await harness.save(Harness.snapshot([.person(Harness.friend)]), on: started.socket)

        #expect(event.tags == [.publicKey(Samples.seller.publicKey)])
        #expect(event.content.isEmpty)
    }

    @Test("What another app keeps in the list stays where it is, and new items go where the privacy says")
    func anotherAppsItemsStay() async throws {
        let harness = Harness()
        let petname = Event.Tag("p", [Samples.operatorKey.publicKey.hexEncodedString(), "", "a name"])
        let existing = try await Harness.list(
            public: [.person(Samples.seller.publicKey), .other(petname)],
            private: [.word("spoiler")]
        )
        let (started, _) = try await harness.started(answering: [existing])
        let snapshot = Harness.snapshot([.person(Harness.friend), .word("spoiler"), .topic("cars")])

        let event = try await harness.save(snapshot, on: started.socket)

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.person(Samples.seller.publicKey), .other(petname)])
        #expect(list.privateItems == [.word("spoiler"), .topic("cars")])
        #expect(event.createdAt == Samples.now)
    }

    @Test("An item the person unblocked leaves the relays' list, wherever it was")
    func unblockingRemoves() async throws {
        let harness = Harness()
        let existing = try await Harness.list(public: [.person(Samples.seller.publicKey)], private: [.word("spoiler")])
        let (started, _) = try await harness.started(answering: [existing])

        let event = try await harness.save(Harness.snapshot([.word("spoiler")]), on: started.socket)

        let list = try await Harness.opened(event)
        #expect(list.publicItems.isEmpty)
        #expect(list.privateItems == [.word("spoiler")])
    }

    @Test("A list holding what the relays already hold isn't sent again")
    func nothingNewIsNotSent() async throws {
        let harness = Harness()
        let existing = try await Harness.list(private: [.word("spoiler")])
        let (started, _) = try await harness.started(answering: [existing])

        let snapshot = Harness.snapshot([.word("spoiler"), .subject(.sample("listing-42"))])
        try #require(await harness.saveSendingNothing(snapshot))
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
    }

    @Test("A list another app sealed in a form the kit can't open is never written over until the person agrees")
    func unreadableContentIsRefused() async throws {
        let harness = Harness()
        let sealedElsewhere = try Harness.listSealedWithNIP04(public: [.person(Samples.stranger.publicKey)])
        let (started, change) = try await harness.started(answering: [sealedElsewhere])
        let received = try #require(change)
        #expect(received.items.keys.sorted { "\($0)" < "\($1)" } == [.person(Harness.neighbour)])
        #expect(received.removals.isEmpty)

        let snapshot = Harness.snapshot([.person(Harness.neighbour), .word("spoiler")])
        try #require(await harness.saveSendingNothing(snapshot))
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
        #expect(await harness.store.holdsUnreadableItems)

        let store = harness.store
        let discarding = Task { await store.discardUnreadableItems() }
        let event = try await ReportHarness.nextEvent(on: started.socket)
        started.socket.deliver(ReportHarness.accepted(event))
        await discarding.value

        let list = try await Harness.opened(event)
        #expect(list.unreadablePrivateContent == nil)
        #expect(list.publicItems == [.person(Samples.stranger.publicKey)])
        #expect(list.privateItems == [.word("spoiler")])
        #expect(await harness.store.holdsUnreadableItems == false)
    }

    @Test("A newer version from another device comes in with what it added and what it removed, and the list merges it")
    func aNewerVersionMerges() async throws {
        let harness = Harness()
        let blocks = BlockList(store: harness.store, clock: ManualClock(), now: { Samples.now })
        let socket = try await harness.relay.open()
        let starting = Task { try await blocks.start() }
        let (subscription, _) = try await harness.relay.nextRequest(on: socket)
        let first = try await Harness.list(private: [.person(Samples.seller.publicKey), .word("spoiler")], age: 120)
        socket.answer(subscription, with: [first])
        try await starting.value
        #expect(await eventually { blocks.isBlocked(Harness.friend) })

        let newer = try await Harness.list(private: [.word("spoiler"), .topic("cars")], age: 60)
        socket.deliver(.event(subscriptionID: subscription, newer))

        #expect(await eventually { blocks.isBlocked(Harness.friend) == false })
        #expect(blocks.contains(.topic("cars")))
        #expect(blocks.contains(.word("spoiler")))
    }

    @Test("A version older than the one the store has is ignored")
    func anOlderVersionIsIgnored() async throws {
        let harness = Harness()
        let newer = try await Harness.list(private: [.word("spoiler")], age: 60)
        let older = try await Harness.list(private: [.topic("cars")], age: 120)

        let (started, change) = try await harness.started(answering: [newer, older])
        let event = try await harness.save(Harness.snapshot([.word("spoiler"), .word("plot")]), on: started.socket)

        #expect(change?.items.keys.contains(.word("spoiler")) == true)
        #expect(try await Harness.opened(event).privateItems == [.word("spoiler"), .word("plot")])
    }

    @Test("A relay that doesn't take the list now gets it with the next save, and the device keeps it meanwhile")
    func aListTheRelayDoesntTakeIsSentAgain() async throws {
        let files = InMemoryFileStore()
        let harness = Harness(files: files)
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [])
        let first = Harness.snapshot([.word("spoiler")])

        _ = try await harness.save(first, on: started.socket) { event in
            ReportHarness.answer(event, isAccepted: false, "rate-limited: slow down")
        }
        #expect(try await Harness(files: files).store.load() == first)
        let second = try await harness.save(Harness.snapshot([.word("spoiler"), .topic("cars")]), on: started.socket)

        #expect(Set(try await Harness.opened(second).privateItems) == [.word("spoiler"), .topic("cars")])
    }

    @Test("A relaunch sends what the relays missed: the relays' copy last seen comes in, and the list saves again")
    func aRelaunchCatchesUp() async throws {
        let files = InMemoryFileStore()
        let harness = Harness(files: files)
        let existing = try await Harness.list(private: [.word("spoiler")])
        let (started, _) = try await harness.started(answering: [existing])
        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("spoiler")])))
        _ = try await harness.save(Harness.snapshot([.word("spoiler"), .topic("cars")]), on: started.socket) { event in
            ReportHarness.answer(event, isAccepted: false, "error: the disk is full")
        }

        let relaunched = Harness(files: files)
        let changes = relaunched.store.remoteChanges()
        _ = try await relaunched.store.load()
        var iterator = changes.makeAsyncIterator()

        #expect(await iterator.next()?.items.keys.sorted { "\($0)" < "\($1)" } == [.word("spoiler")])
    }

    @Test("Removing for a wipe removes the device's copies and leaves the person's list on the relays")
    func removing() async throws {
        let files = InMemoryFileStore()
        let harness = Harness(files: files)
        let started = try await harness.started()
        started.socket.answer(started.subscription, with: [])
        _ = try await harness.save(Harness.snapshot([.word("spoiler")]), on: started.socket)

        try await harness.store.remove()

        #expect(try files.load("blocks/list.json") == nil)
        #expect(try files.load("blocks/relays.json") == nil)
        #expect(ReportHarness.eventCount(on: started.socket) == 1)
        #expect(try await Harness(files: files).store.load() == nil)
    }
}
