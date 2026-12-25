import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// What a save waits for before it writes the person's list: every relay's copy, however long it takes, and the newest
/// version opened, so it never writes over what it hasn't read.
extension NostrBlockListStoreTests {
    @Test("A list saved before the relay's copy waits for it past the pool's time limit, and keeps what it holds")
    func aSaveWaitsForEveryCopy() async throws {
        // The pool's own time limit for the relays' copies has passed at once: it isn't taken for the relay's copy.
        let harness = Harness(pool: RelayPool.Configuration(storedEventsTimeout: .zero))
        let changes = harness.store.remoteChanges()
        let started = try await harness.started()

        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))

        let copy = try await Harness.list(
            public: [.other(Harness.petname)], private: [.word("spoiler"), .other(Harness.noteWithRelay)]
        )
        started.socket.answer(started.subscription, with: [copy])
        var iterator = changes.makeAsyncIterator()
        let change = try #require(await iterator.next())
        try #require(await harness.hasEveryCopy())
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
        #expect(Array(change.items.keys) == [.word("spoiler")])

        // As a block list does, the list merges the relay's copy, and saves again.
        let event = try await harness.save(Harness.snapshot([.word("spoiler"), .word("plot")]), on: started.socket)

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.other(Harness.petname)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(ReportHarness.eventCount(on: started.socket) == 1)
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

        // The next save opens it: it comes in, so the list merges it and saves again.
        try #require(await harness.saveSendingNothing(Harness.snapshot([.word("plot")])))
        var iterator = changes.makeAsyncIterator()
        let change = try #require(await iterator.next())
        #expect(Array(change.items.keys) == [.word("spoiler")])
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
        let event = try await harness.save(Harness.snapshot([.word("spoiler"), .word("plot")]), on: started.socket)

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.other(Harness.petname)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(await harness.store.holdsUnreadableItems == false)
    }

    @Test("A save while a newer version is being opened waits for it, and the list goes out built on it")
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
        let saving = Task { try await store.save(Harness.snapshot([.person(Harness.friend), .word("plot")])) }
        try #require(await eventually { await store.isPublishing })
        clock.advance(by: .seconds(1))
        try await saving.value

        #expect(ReportHarness.eventCount(on: started.socket) == 0)
        let change = try #require(await changes.next())
        #expect(change.items.keys.sorted { "\($0)" < "\($1)" } == [.person(Harness.friend), .word("spoiler")])

        // The list merges that version, and saves again: the signer seals the list, then signs it.
        let merged = Harness.snapshot([.person(Harness.friend), .word("spoiler"), .word("plot")])
        let sending = Task { try await harness.save(merged, on: started.socket) }
        for _ in 0..<2 {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(1))
        }
        let event = try await sending.value

        let list = try await Harness.opened(event)
        #expect(list.publicItems == [.person(Samples.seller.publicKey)])
        #expect(list.privateItems == [.word("spoiler"), .other(Harness.noteWithRelay), .word("plot")])
        #expect(event.createdAt > newer.createdAt)
    }
}
