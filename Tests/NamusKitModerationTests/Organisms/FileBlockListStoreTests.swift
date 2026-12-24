import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// A block list kept in a file: its format, a file a newer version wrote, and a store that fails.
@Suite(.timeLimit(.minutes(1)))
struct FileBlockListStoreTests {
    let files = InMemoryFileStore()

    static func snapshot() throws -> BlockList.Snapshot {
        BlockList.Snapshot(
            items: [
                .person(try #require(PersonID(rawValue: "person-1"))): Date(timeIntervalSinceReferenceDate: 10),
                .word("spoiler"): Date(timeIntervalSinceReferenceDate: 20),
                .topic("foot:ball"): Date(timeIntervalSinceReferenceDate: 30),
                .subject(try #require(ContentID(rawValue: "item-1"))): Date(timeIntervalSinceReferenceDate: 40)
            ],
            removals: [.word("rumour"): Date(timeIntervalSinceReferenceDate: 50)],
            updatedDate: Date(timeIntervalSinceReferenceDate: 50)
        )
    }

    @Test("A snapshot saved is the snapshot loaded, and nothing saved loads as nothing")
    func roundTrip() async throws {
        let store = FileBlockListStore(store: files)
        #expect(try await store.load() == nil)
        let snapshot = try Self.snapshot()
        try await store.save(snapshot)
        #expect(try await store.load() == snapshot)
        #expect(try await FileBlockListStore(store: files).load() == snapshot)
    }

    @Test("The file is its format's version, then the list as JSON, keyed by each item's kind and value")
    func format() async throws {
        let store = FileBlockListStore(store: files, path: "people/blocks.json")
        try await store.save(try Self.snapshot())
        let data = try #require(try files.load("people/blocks.json"))
        #expect(data.first == 1)
        let json = try #require(String(bytes: data.dropFirst(), encoding: .utf8))
        #expect(json == #"{"items":{"person:person-1":10,"subject:item-1":40,"topic:foot:ball":30,"word:spoiler":20},"#
            + #""removals":{"word:rumour":50},"updatedDate":50}"#)
    }

    @Test("A file in a newer format loads as nothing, and is never saved over")
    func newerFormat() async throws {
        let newer = Data([2]) + Data(#"{"future":true}"#.utf8)
        try files.save(newer, to: "blocks.json")
        let store = FileBlockListStore(store: files)
        #expect(try await store.load() == nil)
        await #expect(throws: ModerationError.storeFailed) { try await store.save(try Self.snapshot()) }
        #expect(try files.load("blocks.json") == newer)
    }

    @Test("An entry this version doesn't read is left out alone: the rest of the list loads, and still blocks")
    func entryLeftOut() async throws {
        // "person:" names a person by empty text, which IdentifierLimits refuses; "colour:" is a kind no version knows.
        let json = #"{"items":{"colour:red":30,"person:":10,"person:person-1":20},"#
            + #""removals":{"subject:":40,"word:rumour":50},"updatedDate":50}"#
        let file = Data([1]) + Data(json.utf8)
        try files.save(file, to: "blocks.json")
        let person = BlockList.Item.person(try #require(PersonID(rawValue: "person-1")))
        #expect(try await FileBlockListStore(store: files).load() == BlockList.Snapshot(
            items: [person: Date(timeIntervalSinceReferenceDate: 20)],
            removals: [.word("rumour"): Date(timeIntervalSinceReferenceDate: 50)],
            updatedDate: Date(timeIntervalSinceReferenceDate: 50)
        ))

        let clock = ManualClock()
        let list = BlockList(store: FileBlockListStore(store: files), clock: clock, now: { clock.date })
        try await list.start()
        #expect(list.isBlocked(try #require(PersonID(rawValue: "person-1"))))
        #expect(list.snapshot.items.count == 1)
    }

    @Test(
        "A file that doesn't parse, or has no version, loads as nothing: the list starts, and its save replaces it",
        arguments: [Data([1]) + Data("not json".utf8), Data()]
    )
    func unreadable(file: Data) async throws {
        try files.save(file, to: "blocks.json")
        let clock = ManualClock()
        let list = BlockList(store: FileBlockListStore(store: files), clock: clock, now: { clock.date })
        try await list.start()
        #expect(list.snapshot.items.isEmpty)

        let person = BlockList.Item.person(try #require(PersonID(rawValue: "person-1")))
        try await list.block(person)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { (try? files.load("blocks.json")) != file })
        #expect(try await FileBlockListStore(store: files).load()?.items.keys.contains(person) == true)
    }

    @Test(
        "A file store's failure surfaces as storeFailed",
        arguments: [FaultInjectingFileStore.Operation.load, .save, .remove]
    )
    func failures(operation: FaultInjectingFileStore.Operation) async throws {
        let faulty = FaultInjectingFileStore(files)
        let store = FileBlockListStore(store: faulty)
        faulty.fail([operation], with: operation == .load ? CoreError.deviceLocked : CoreError.outOfSpace)
        await #expect(throws: ModerationError.storeFailed) {
            switch operation {
            case .load: _ = try await store.load()
            case .save: try await store.save(try Self.snapshot())
            default: try await store.remove()
            }
        }
    }

    @Test("Removing deletes the file")
    func remove() async throws {
        let store = FileBlockListStore(store: files)
        try await store.save(try Self.snapshot())
        try await store.remove()
        #expect(try files.load("blocks.json") == nil)
        #expect(try await store.load() == nil)
    }

    @Test("A file has no other device: its stream of remote changes ends at once")
    func noRemoteChanges() async {
        var changes = FileBlockListStore(store: files).remoteChanges().makeAsyncIterator()
        let first = await changes.next()
        #expect(first == nil)
    }
}
