import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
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
            Written(.debug, "Every relay answered for the list: 1 of 1 sent a copy"),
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
            "debug: Every relay answered for the list: 1 of 1 sent a copy",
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

    @Test("Saving before every relay's copy, and a version the signer can't open now, hold the list back with a reason")
    func blockStoreLogsWaiting() async throws {
        let signer = FakeSigner(BlockStoreHarness.owner, answers: [.timeout, .timeout])
        let harness = BlockStoreHarness(signer: signer, log: log)
        let copy = try await BlockStoreHarness.list(private: [.word("spoiler")])
        let started = try await harness.started()

        try #require(await harness.saveSendingNothing(BlockStoreHarness.snapshot([.word("plot")])))
        started.socket.answer(started.subscription, with: [copy])
        try #require(await harness.hasEveryCopy())
        _ = try await harness.save(BlockStoreHarness.snapshot([.word("plot")]), on: started.socket)

        let notOpened = """
            Couldn't open a version of the list now: SignerError.timedOut; it's opened again with the next save
            """
        #expect(blockEntries.dropFirst(2) == [
            Written(.debug, "Saved on the device: the relays get the list once every one has sent its copy"),
            Written(.warning, notOpened),
            Written(.debug, "Every relay answered for the list: 1 of 1 sent a copy"),
            Written(.warning, notOpened),
            Written(.warning, "Held the list back: the newest version on the relays isn't opened yet"),
            Written(.info, "A newer version of the list came in: 1 items, 0 removed"),
            Written(.info, "Sent the list of 2 items: accepted")
        ])
    }

    @Test("A relay closing the list's request is a notice, and once every relay has, saves stay on the device")
    func blockStoreLogsClosing() async throws {
        let harness = BlockStoreHarness(log: log)
        let store = harness.store
        let started = try await harness.started()

        try #require(await harness.saveSendingNothing(BlockStoreHarness.snapshot([.word("plot")])))
        started.socket.deliver(.closed(
            subscriptionID: started.subscription, reason: RelayReason("blocked: not on this relay")
        ))
        try #require(await eventually { await store.following == nil })

        #expect(blockEntries.dropFirst(2) == [
            Written(.debug, "Saved on the device: the relays get the list once every one has sent its copy"),
            Written(.notice, "A relay closed the list's subscription: blocked; it isn't sent the list"),
            Written(.debug, "Every relay answered for the list: 0 of 1 sent a copy"),
            Written(.warning, "Held the list back: no relay sent its copy of the list"),
            Written(.notice, "Stopped following the list: the relays closed its subscription; saves stay on the device")
        ])
        #expect(ReportHarness.eventCount(on: started.socket) == 0)
    }
}
