import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// What the catalogue logs, and what no entry of the kit shows.
extension LogCoverageTests {
    /// The entries the catalogue wrote, in order.
    var catalogueEntries: [Written] {
        written(under: "moderation-nostr.catalogue")
    }

    @Test("The catalogue logs what it read, a report key it ignored, and the fallbacks it took")
    func catalogueLogsReadsAndFallbacks() async throws {
        let read = CatalogueHarness(log: log)
        let socket = try await read.relay.open()
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", ["abc"])])
        _ = try await read.load(answering: [copy], on: socket)
        let empty = CatalogueHarness(log: log)
        let emptySocket = try await empty.relay.open()
        _ = try await empty.load(answering: [], on: emptySocket)
        _ = try await empty.answering([], on: emptySocket) { await $0.reportKey() }

        #expect(catalogueEntries == [
            Written(.warning, "Ignored the catalogue's report key: its tag holds no key"),
            Written(.debug, "Read the operator's catalogue: 1 reasons"),
            Written(.notice, "No valid catalogue from the relays or kept: using the app's own"),
            Written(.notice, "No valid catalogue from the relays or kept: no report key announced")
        ])
    }

    @Test("A data wipe logs the catalogue's removal, and a store that can't remove it as an error")
    func catalogueWipeLogs() async throws {
        let store = FaultInjectingFileStore()
        let harness = CatalogueHarness(store: store, log: log)
        var registry = Registry()
        harness.source.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore())
        store.fail([.remove], with: CoreError.deviceLocked)

        _ = await wipe.run()
        store.stopFailing()
        _ = await wipe.resume()

        #expect(catalogueEntries == [
            Written(.error, "Couldn't remove the kept catalogue, for a data wipe: CoreError.deviceLocked"),
            Written(.info, "Removed the kept catalogue, for a data wipe")
        ])
    }

    @Test("No entry shows a subject, a person, a key, a label's words, the namespace or the catalogue's words")
    func noPersonalDataGetsThrough() async throws {
        let vocabulary = OperatorFeed.Vocabulary(values: ["quarantined"], removal: "purged")
        let harness = FeedHarness(vocabulary: vocabulary, log: log)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let seller = FeedHarness.person(Samples.seller)
        let message = try FeedHarness.messageID()
        await harness.feed.follow([
            .item(Samples.contentID(Samples.bicycle), owner: seller),
            .message(Samples.contentID(message), in: .sample("conversation-1"), author: seller),
            try #require(.person(seller))
        ])
        _ = try await harness.relay.nextRequest(on: started.socket)
        started.socket.answer(started.id, with: [
            try FeedHarness.label(["quarantined", "spam"], on: [.address(Samples.bicycle)]),
            try FeedHarness.label(["quarantined"], on: [.event(message)], age: 50),
            try FeedHarness.label(["purged"], on: [.person(Samples.seller.publicKey)], age: 40)
        ])
        for await change in changes where change == .denyList {
            break
        }
        let reportKey = PrivateKey(testSeed: "report-desk").publicKey.hexEncodedString()
        let catalogue = CatalogueHarness(log: log)
        let socket = try await catalogue.relay.open()
        let copy = try CatalogueHarness.copy(tags: [Event.Tag("report-key", [reportKey])])
        let refused = try CatalogueHarness.copy("not a catalogue", age: 30)
        _ = try await catalogue.load(answering: [copy, refused], on: socket)

        let entries = sink.entries
        let hidden = [
            Samples.namespace, "quarantined", "purged", "spam", Samples.bicycle.tagValue, "bicycle", "conversation-1",
            message.hexEncodedString(), seller.rawValue, Samples.seller.publicKey.hexEncodedString(),
            Samples.operatorKey.publicKey.hexEncodedString(), FeedHarness.person(Samples.operatorKey).rawValue,
            "Scam", "धोखा", "report-catalogue", reportKey, "not a catalogue"
        ]
        #expect(entries.count >= 10)
        for entry in entries {
            #expect(Set(LogCoverage.categories.values).union([LogCoverage.documentCategory]).contains(entry.category))
            for text in hidden {
                #expect(!entry.message.contains(text), "\(entry.message)")
            }
        }
    }
}
