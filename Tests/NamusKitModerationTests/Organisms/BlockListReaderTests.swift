import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// The block list's reader: a value that answers at once, following the list, or reading a store's last save for an
/// app extension.
@Suite(.timeLimit(.minutes(1)))
struct BlockListReaderTests {
    let clock = ManualClock()

    func makeList(store: any BlockListStore) -> BlockList {
        BlockList(store: store, clock: clock, now: { [clock] in clock.date })
    }

    @Test("A list's reader follows each block and unblock as it's made")
    func followsTheList() async throws {
        let list = makeList(store: InMemoryBlockListStore())
        let reader = list.reader
        let person = try #require(PersonID(rawValue: "person-1"))
        try await list.start()

        try await list.block(.person(person))
        try await list.block(.word("spoiler"))
        #expect(reader.isBlocked(person))
        #expect(reader.contains(.word("spoiler")))
        #expect(reader.snapshot == list.snapshot)

        await list.unblock(.person(person))
        #expect(reader.isBlocked(person) == false)
        #expect(reader.contains(.person(person)) == false)
        #expect(reader.snapshot == list.snapshot)
    }

    @Test("A reader from a store sees the last save, once, and never saves to the store")
    func readsTheLastSave() async throws {
        let files = FaultInjectingFileStore()
        let store = FileBlockListStore(store: files)
        let list = makeList(store: store)
        let person = try #require(PersonID(rawValue: "person-1"))
        try await list.start()
        try await list.block(.person(person))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { files.callCount(of: .save) == 1 })

        let reader = try await BlockList.reader(from: store)
        #expect(reader.isBlocked(person))
        #expect(reader.snapshot == list.snapshot)

        // It read the store once: later changes are the next reader's.
        await list.unblock(.person(person))
        #expect(reader.isBlocked(person))
        #expect(files.callCount(of: .save) == 1)
    }

    @Test("A reader from a store that holds nothing blocks nothing")
    func emptyStore() async throws {
        let reader = try await BlockList.reader(from: InMemoryBlockListStore())
        #expect(reader.snapshot.items.isEmpty)
        #expect(reader.isBlocked(try #require(PersonID(rawValue: "person-1"))) == false)
    }

    @Test("A reader from a store that can't be read throws storeFailed")
    func lockedStore() async throws {
        let files = FaultInjectingFileStore()
        files.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: ModerationError.storeFailed) {
            _ = try await BlockList.reader(from: FileBlockListStore(store: files))
        }
    }
}
