import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// What the block list and its file write: what is blocked and unblocked by kind only, saves and merges by count, and
/// what fails, never a word, a topic or an identifier.
///
/// The tests block, unblock and merge people, words, topics and subjects whose values are secrets, and check that no
/// entry shows one.
extension LogCoverageTests {
    static let secrets = [
        "alice-secret", "bob-secret", "s3cret-word", "s3cret-topic", "s3cret-subject", "s3cret-thread"
    ]

    @Test("The list logs blocks, unblocks and refusals by kind, saves and merges by count, and no item")
    func blockListEntries() async throws {
        let sink = InMemoryLogSink()
        let clock = ManualClock()
        let store = InMemoryBlockListStore()
        let list = BlockList(
            store: store,
            limits: BlockList.Limits(maximumItems: 2),
            clock: clock,
            now: { clock.date },
            log: Self.log(sink)
        )
        let alice = BlockList.Item.person(try #require(PersonID(rawValue: "alice-secret")))
        let subject = BlockList.Item.subject(try #require(ContentID(rawValue: "s3cret-subject")))

        try await list.start()
        try await list.block(alice)
        try await list.block(alice)
        try await list.block(.word("s3cret-word"))
        await #expect(throws: ModerationError.listFull) { try await list.block(.topic("s3cret-topic")) }
        await list.unblock(.word("s3cret-word"))
        await list.unblock(.word("s3cret-word"))
        try await list.block(subject)
        await list.unblock(subject)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        _ = await sink.waitForEntry { $0.message.hasPrefix("Saved") }
        store.receive(BlockList.Snapshot(
            items: [
                .topic("s3cret-topic"): clock.date,
                .subject(try #require(ContentID(rawValue: "s3cret-thread"))): clock.date
            ],
            removals: [.person(try #require(PersonID(rawValue: "bob-secret"))): clock.date],
            updatedDate: clock.date
        ))
        _ = await sink.waitForEntry { $0.message.hasPrefix("Merged") }

        Self.expect(sink, [
            (.info, "Started with 0 items and 0 removals"),
            (.info, "Blocked a person: 1 items"),
            (.debug, "Already blocked: a person"),
            (.info, "Blocked a word: 2 items"),
            (.warning, "Refused to block a topic: the list holds its 2 items"),
            (.info, "Unblocked a word: 1 items"),
            (.debug, "Not blocked: a word"),
            (.info, "Blocked a subject: 2 items"),
            (.info, "Unblocked a subject: 1 items"),
            (.debug, "Saved 1 items and 2 removals"),
            (.debug, "Merged another device's list: 3 items and 3 removals")
        ], category: "moderation.blocks")
    }

    @Test("The list logs a store it can't read or save to, and the wipe")
    func blockListFailures() async throws {
        let sink = InMemoryLogSink()
        let clock = ManualClock()
        let files = FaultInjectingFileStore()
        let list = BlockList(
            store: FileBlockListStore(store: files), clock: clock, now: { clock.date }, log: Self.log(sink)
        )

        files.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: ModerationError.storeFailed) { try await list.start() }
        files.stopFailing()
        try await list.start()
        files.fail([.save], with: CoreError.outOfSpace)
        try await list.block(.person(try #require(PersonID(rawValue: "alice-secret"))))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        _ = await sink.waitForEntry { $0.message.hasPrefix("Couldn't save") }
        var registry = Registry()
        list.register(into: &registry)
        files.fail([.remove], with: CoreError.permissionDenied)
        #expect(await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run().isComplete == false)
        files.stopFailing()
        #expect(await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run().isComplete)

        Self.expect(sink, [
            (.error, "Couldn't read the store: ModerationError.storeFailed; saving nothing until it can be read"),
            (.info, "Started with 0 items and 0 removals"),
            (.info, "Blocked a person: 1 items"),
            (.error, "Couldn't save the list: ModerationError.storeFailed; saving again with the next change"),
            (.error, "Couldn't remove the saved list: ModerationError.storeFailed"),
            (.info, "Removed every block")
        ], category: "moderation.blocks")
    }

    @Test("The list logs a start that meets a wipe under way, and one a wipe overtakes")
    func blockListStartsMeetingAWipe() async throws {
        let sink = InMemoryLogSink()
        let clock = ManualClock()
        let store = HeldBlockListStore()
        let list = BlockList(store: store, clock: clock, now: { clock.date }, log: Self.log(sink))
        var registry = Registry()
        list.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore())

        await store.hold(.load)
        let starting = Task { try await list.start() }
        #expect(await eventually { await store.waitingCount(of: .load) == 1 })
        await store.hold(.remove)
        let wiping = Task { await wipe.run() }
        #expect(await eventually { await store.waitingCount(of: .remove) == 1 })
        await #expect(throws: ModerationError.storeFailed) { try await list.start() }
        await store.release(.load)
        await #expect(throws: ModerationError.storeFailed) { try await starting.value }
        await store.release(.remove)
        #expect(await wiping.value.isComplete)

        Self.expect(sink, [
            (.notice, "Didn't start: a wipe is under way"),
            (.notice, "Didn't start: a wipe ran while the store was read, so what it read is dropped"),
            (.info, "Removed every block")
        ], category: "moderation.blocks")
    }

    @Test("The file store logs what fails by the error's kind, never an item, and a newer file it leaves untouched")
    func fileStoreEntries() async throws {
        let sink = InMemoryLogSink()
        let files = FaultInjectingFileStore()
        let store = FileBlockListStore(store: files, log: Self.log(sink))
        let snapshot = BlockList.Snapshot(
            items: [
                .person(try #require(PersonID(rawValue: "alice-secret"))): .distantPast,
                .word("s3cret-word"): .distantPast
            ],
            updatedDate: .distantPast
        )

        files.fail([.load], with: CoreError.deviceLocked)
        _ = try? await store.load()
        files.stopFailing()
        files.fail([.save], with: CoreError.outOfSpace)
        try? await store.save(snapshot)
        files.fail([.remove], with: CoreError.permissionDenied)
        try? await store.remove()
        files.stopFailing()
        var unencodable = snapshot
        unencodable.items[.topic("s3cret-topic")] = Date(timeIntervalSinceReferenceDate: .infinity)
        try? await store.save(unencodable)
        try files.save(Data([1]) + Data(#"{"items":{"person:alice-secret":"soon"}}"#.utf8), to: "blocks.json")
        _ = try? await store.load()
        try files.save(
            Data([1]) + Data(#"{"items":{"person:":1,"person:alice-secret":2},"removals":{},"updatedDate":2}"#.utf8),
            to: "blocks.json"
        )
        _ = try? await store.load()
        try files.save(Data(), to: "blocks.json")
        _ = try? await store.load()
        try files.save(Data([2]), to: "blocks.json")
        _ = try? await store.load()
        try? await store.save(snapshot)

        Self.expect(sink, [
            (.error, "Couldn't read the file: CoreError.deviceLocked"),
            (.error, "Couldn't save the file: CoreError.outOfSpace"),
            (.error, "Couldn't remove the file: CoreError.permissionDenied"),
            (.error, "Couldn't encode the list: "),
            (.error, "The file doesn't parse: "),
            (.warning, "Left out 1 of the file's entries, which this version doesn't read; the rest loads"),
            (.error, "The file has no version: WireError.truncated"),
            (.notice, "The file is in a newer format, version 2: it reads as empty, and is left untouched"),
            (.warning, "Didn't save over the file in a newer format, version 2")
        ], category: "moderation.block-file")
    }

    // MARK: Helpers

    /// A log at every level into `sink`, with a redactor.
    static func log(_ sink: InMemoryLogSink) -> Log {
        Log(
            category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(0..<32)),
            now: { .distantPast }
        )
    }

    /// Checks that `sink` holds `expected` in order, each entry's message starting as given, all under `category`, and
    /// that none shows a secret.
    static func expect(
        _ sink: InMemoryLogSink,
        _ expected: [(LogLevel, String)],
        category: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let entries = sink.entries
        #expect(entries.map(\.level) == expected.map { $0.0 }, sourceLocation: sourceLocation)
        for (entry, (_, start)) in zip(entries, expected) {
            #expect(entry.message.hasPrefix(start), "\(entry.message)", sourceLocation: sourceLocation)
        }
        #expect(entries.allSatisfy { $0.category == category }, sourceLocation: sourceLocation)
        for secret in secrets {
            #expect(entries.allSatisfy { !$0.message.contains(secret) }, sourceLocation: sourceLocation)
        }
    }
}
