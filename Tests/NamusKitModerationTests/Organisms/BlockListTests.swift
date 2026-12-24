import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// The person's block list: what it blocks, the limit it keeps to, the saves it makes on the clock it's given, the
/// changes another device saves, and the wipe.
@Suite(.timeLimit(.minutes(1)))
struct BlockListTests {
    let clock = ManualClock()
    let store = InMemoryBlockListStore()

    func makeList(
        store: any BlockListStore,
        limits: BlockList.Limits = BlockList.Limits()
    ) -> BlockList {
        BlockList(store: store, limits: limits, clock: clock, now: { [clock] in clock.date })
    }

    static func person(_ text: String) throws -> PersonID {
        try #require(PersonID(rawValue: text))
    }

    // MARK: Saves

    @Test("A run of quick changes makes one save, once the save delay has passed")
    func oneSaveForARunOfChanges() async throws {
        let list = makeList(store: store)
        try await list.start()
        try await list.block(.person(Self.person("a")))
        try await list.block(.word("spoiler"))
        await list.unblock(.word("spoiler"))
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(5)])
        #expect(store.saveCount == 0)

        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 1 })
        #expect(store.snapshot == list.snapshot)
        #expect(clock.sleeperCount == 0)
    }

    @Test("Changes after a save make another, after its own delay")
    func laterChangesSaveAgain() async throws {
        let list = makeList(store: store)
        try await list.start()
        try await list.block(.topic("football"))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 1 })

        try await list.block(.topic("cricket"))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 2 })
        #expect(store.snapshot?.items.count == 2)
    }

    @Test("Nothing is saved before the list has read its store, so a store it couldn't read isn't saved over")
    func noSaveBeforeStart() async throws {
        let files = FaultInjectingFileStore()
        files.fail([.load], with: CoreError.deviceLocked)
        let list = makeList(store: FileBlockListStore(store: files))
        await #expect(throws: ModerationError.storeFailed) { try await list.start() }

        try await list.block(.person(Self.person("a")))
        #expect(clock.sleeperCount == 0)
        #expect(files.callCount(of: .save) == 0)
        #expect(list.isBlocked(try Self.person("a")))
    }

    // MARK: Blocking

    @Test("A block past the limit is refused, and blocking again what's blocked changes nothing")
    func limit() async throws {
        let list = makeList(store: store, limits: BlockList.Limits(maximumItems: 2))
        try await list.start()
        try await list.block(.person(Self.person("a")))
        try await list.block(.person(Self.person("b")))
        let before = list.snapshot
        let third = BlockList.Item.person(try Self.person("c"))

        await #expect(throws: ModerationError.listFull) { try await list.block(third) }
        try await list.block(.person(Self.person("a")))
        #expect(list.snapshot == before)
        #expect(list.contains(third) == false)
    }

    @Test("The default limit is 500 items, and removals are kept 30 days")
    func defaultLimits() {
        let limits = BlockList.Limits()
        #expect(limits.maximumItems == 500)
        #expect(limits.keepRemovals == .seconds(30 * 86_400))
    }

    @Test("Unblocking records a removal, dated by the list's clock, and blocking again drops it")
    func unblockRecordsARemoval() async throws {
        let list = makeList(store: store)
        try await list.start()
        let person = BlockList.Item.person(try Self.person("a"))
        try await list.block(person)
        clock.advance(by: .seconds(60))

        await list.unblock(person)
        #expect(list.snapshot.items[person] == nil)
        #expect(list.snapshot.removals == [person: clock.date])
        #expect(list.snapshot.updatedDate == clock.date)

        clock.advance(by: .seconds(60))
        try await list.block(person)
        #expect(list.snapshot.items == [person: clock.date])
        #expect(list.snapshot.removals.isEmpty)
    }

    @Test("Unblocking what isn't blocked changes nothing")
    func unblockingNothing() async throws {
        let list = makeList(store: store)
        try await list.start()
        let before = list.snapshot
        await list.unblock(.word("spoiler"))
        #expect(list.snapshot == before)
        #expect(clock.sleeperCount == 0)
    }

    @Test("Each change reaches every stream of updates, after the list as it was")
    func updates() async throws {
        let list = makeList(store: store)
        try await list.start()
        var updates = list.updates().makeAsyncIterator()
        let first = await updates.next()
        #expect(first?.items.isEmpty == true)

        try await list.block(.word("spoiler"))
        let next = await updates.next()
        #expect(next?.items.keys.contains(.word("spoiler")) == true)
    }

    // MARK: Starting and other devices

    @Test("Starting reads the saved list, keeps the blocks made before it, and prunes removals past 30 days")
    func startMergesAndPrunes() async throws {
        let saved = BlockList.Item.person(try Self.person("saved"))
        let old = BlockList.Item.person(try Self.person("old"))
        let recent = BlockList.Item.word("recent")
        let store = InMemoryBlockListStore(BlockList.Snapshot(
            items: [saved: clock.date.addingTimeInterval(-86_400)],
            removals: [
                old: clock.date.addingTimeInterval(-30 * 86_400 - 1),
                recent: clock.date.addingTimeInterval(-30 * 86_400)
            ],
            updatedDate: clock.date.addingTimeInterval(-86_400)
        ))
        let list = makeList(store: store)
        try await list.block(.topic("early"))

        try await list.start()
        #expect(Set(list.snapshot.items.keys) == [saved, .topic("early")])
        #expect(Set(list.snapshot.removals.keys) == [recent])
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 1 })
        #expect(store.snapshot == list.snapshot)
    }

    @Test("Another device's change is applied as it comes, and never brings back what was unblocked here since")
    func remoteChangeApplied() async throws {
        let list = makeList(store: store)
        try await list.start()
        let unblocked = BlockList.Item.person(try Self.person("unblocked"))
        let added = BlockList.Item.person(try Self.person("added"))
        let blockedDate = clock.date
        try await list.block(unblocked)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 1 })
        clock.advance(by: .seconds(55))
        await list.unblock(unblocked)

        store.receive(BlockList.Snapshot(
            items: [unblocked: blockedDate, added: clock.date],
            updatedDate: clock.date.addingTimeInterval(1)
        ))
        #expect(await eventually { list.contains(added) })
        #expect(list.contains(unblocked) == false)

        // The merged list differs from the other device's, so it's saved for every device to merge.
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.saveCount == 2 })
        #expect(store.snapshot?.items[unblocked] == nil)
        #expect(store.snapshot?.items[added] != nil)
    }

    // MARK: Wiping

    @Test("A data wipe clears the list and removes its file, and a save that was due never comes")
    func dataWipe() async throws {
        let files = InMemoryFileStore()
        let list = makeList(store: FileBlockListStore(store: files))
        try await list.start()
        try await list.block(.person(Self.person("a")))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { (try? files.load("blocks.json")) != nil })

        try await list.block(.word("spoiler"))
        var registry = Registry()
        list.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        #expect(await wipe.run().isComplete)

        #expect(list.snapshot.items.isEmpty)
        #expect(list.snapshot.removals.isEmpty)
        #expect(try files.load("blocks.json") == nil)
        clock.advance(by: .seconds(5))
        #expect(clock.sleeperCount == 0)
        #expect(try files.load("blocks.json") == nil)
    }

    @Test("A wipe during a start wins: the start throws, what its read brought is dropped, and the list stays cleared")
    func wipeDuringStart() async throws {
        let old = BlockList.Item.person(try Self.person("old"))
        let store = HeldBlockListStore(BlockList.Snapshot(items: [old: clock.date], updatedDate: clock.date))
        let list = makeList(store: store)
        await store.hold(.load)
        let starting = Task { try await list.start() }
        #expect(await eventually { await store.waitingCount(of: .load) == 1 })

        #expect(await Self.wipe(list).isComplete)
        await store.release(.load)
        await #expect(throws: ModerationError.storeFailed) { try await starting.value }
        #expect(list.snapshot.items.isEmpty)

        // The next start reads the wiped store, and saves the block made before it without what the wipe removed.
        try await list.block(.word("spoiler"))
        try await list.start()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { store.snapshot != nil })
        #expect(store.snapshot?.items.keys.contains(old) == false)
        #expect(list.contains(old) == false)
    }

    @Test("A start while a wipe is under way throws, so what the store still holds isn't brought back")
    func startDuringWipe() async throws {
        let old = BlockList.Item.person(try Self.person("old"))
        let store = HeldBlockListStore(BlockList.Snapshot(items: [old: clock.date], updatedDate: clock.date))
        let list = makeList(store: store)
        try await list.start()
        #expect(list.contains(old))
        await store.hold(.remove)
        let wiping = Task { await Self.wipe(list) }
        #expect(await eventually { await store.waitingCount(of: .remove) == 1 })

        await #expect(throws: ModerationError.storeFailed) { try await list.start() }
        #expect(list.contains(old) == false)
        await store.release(.remove)
        #expect(await wiping.value.isComplete)
        #expect(list.snapshot.items.isEmpty)
        #expect(store.snapshot == nil)
    }

    /// Runs the data wipe of `list` alone.
    static func wipe(_ list: BlockList) async -> DataWipe.Report {
        var registry = Registry()
        list.register(into: &registry)
        return await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
    }
}
