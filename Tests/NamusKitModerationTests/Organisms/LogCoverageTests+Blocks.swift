import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// What the block list and its file write: what is blocked and unblocked by kind only, saves and merges by count, and
/// what fails, never a word, a topic or an identifier.
///
/// Each test blocks a person named "alice-secret" and the word "s3cret-word", and checks that no entry shows them.
extension LogCoverageTests {
    static let secrets = ["alice-secret", "s3cret-word"]

    @Test("The list logs blocks and unblocks by kind, refusals, saves and merges by count, and nothing personal")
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

        try await list.start()
        try await list.block(alice)
        try await list.block(alice)
        try await list.block(.word("s3cret-word"))
        await #expect(throws: ModerationError.listFull) { try await list.block(.topic("s3cret-word")) }
        await list.unblock(.word("s3cret-word"))
        await list.unblock(.word("s3cret-word"))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        _ = await sink.waitForEntry { $0.message.hasPrefix("Saved") }
        store.receive(BlockList.Snapshot(updatedDate: clock.date))
        _ = await sink.waitForEntry { $0.message.hasPrefix("Merged") }

        Self.expect(sink, [
            (.info, "Started with 0 items and 0 removals"),
            (.info, "Blocked a person: 1 items"),
            (.debug, "Already blocked: a person"),
            (.info, "Blocked a word: 2 items"),
            (.warning, "Refused to block a topic: the list holds its 2 items"),
            (.info, "Unblocked a word: 1 items"),
            (.debug, "Not blocked: a word"),
            (.debug, "Saved 1 items and 1 removals"),
            (.debug, "Merged another device's list: 1 items and 1 removals")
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

    @Test("The file store logs what fails as the file store threw it, and a newer file it leaves untouched")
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
        try files.save(Data([1, 0x7B]), to: "blocks.json")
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
            (.error, "The file doesn't parse: "),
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
