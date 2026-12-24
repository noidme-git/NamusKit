import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// What the block store logs: what it follows, takes, holds back and sends, by count, and the relays' verdicts, never
/// an item, a word, a topic or a key.
extension LogCoverageTests {
    /// The entries the block store wrote, in order.
    var blockEntries: [Written] {
        written(under: "moderation-nostr.blocks")
    }

    @Test("The block store logs what it follows, takes and sends, by count, with the relays' verdict")
    func blockStoreLogsCounts() async throws {
        let harness = BlockStoreHarness(log: log)
        let existing = try await BlockStoreHarness.list(private: [.word("spoiler")])
        let (started, _) = try await harness.started(answering: [existing])

        _ = try await harness.save(BlockStoreHarness.snapshot([.word("spoiler"), .topic("cars")]), on: started.socket)
        _ = try await harness.save(
            BlockStoreHarness.snapshot([.person(BlockStoreHarness.friend)]), on: started.socket
        ) { event in
            ReportHarness.answer(event, isAccepted: false, "rate-limited: slow down")
        }
        try await harness.store.remove()

        #expect(blockEntries == [
            Written(.debug, "Following the list on the relays"),
            Written(.debug, "Loaded the device's copy: 0 items"),
            Written(.info, "A newer version of the list came in: 1 items, 0 removed"),
            Written(.debug, "The relays sent their copy of the list"),
            Written(.info, "Sent the list of 2 items: accepted"),
            Written(.warning, "The relays didn't take the list now: retry; it goes with the next save"),
            Written(.info, "Removed the device's copies of the list, for a wipe")
        ])
    }

    @Test("Holding the list back for items it can't open is a warning, and the person's agreement is noted")
    func blockStoreLogsUnreadableItems() async throws {
        let harness = BlockStoreHarness(log: log)
        let sealedElsewhere = try BlockStoreHarness.listSealedWithNIP04(public: [.person(Samples.stranger.publicKey)])
        let (started, _) = try await harness.started(answering: [sealedElsewhere])

        // The list merged the person the relays' copy holds, and blocked a word.
        try #require(await harness.saveSendingNothing(
            BlockStoreHarness.snapshot([.person(BlockStoreHarness.neighbour), .word("spoiler")])
        ))
        let store = harness.store
        let discarding = Task { await store.discardUnreadableItems() }
        let event = try await ReportHarness.nextEvent(on: started.socket)
        started.socket.deliver(ReportHarness.accepted(event))
        await discarding.value

        #expect(blockEntries.dropFirst(2).map(\.description) == [
            "warning: The newest list holds items the kit can't open: 1 others come in",
            "debug: The relays sent their copy of the list",
            "warning: Held the list back: the relays' copy holds items the kit can't open",
            "info: The person agreed to replace the items the kit can't open",
            "info: Sent the list of 2 items: accepted"
        ])
        let logged = sink.entries.map(\.message).joined(separator: "\n")
        for personal in [
            "spoiler", "cars", "friend", "neighbour",
            Samples.stranger.publicKey.hexEncodedString(), Samples.seller.publicKey.hexEncodedString(),
            BlockStoreHarness.owner.publicKey.hexEncodedString()
        ] {
            #expect(!logged.contains(personal), "\(personal)")
        }
    }
}
