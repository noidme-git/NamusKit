import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// What the kit logs: the feed under "moderation-nostr.feed" and the catalogue under "moderation-nostr.catalogue", at
/// the levels docs/KITS.md sets, with counts, the fallbacks taken and error cases, never a subject's identifier, a
/// key, a label's words, the namespace or a word of the catalogue.
///
/// The tests drive the feed and the source over a relay the test plays, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()

    /// The log every type is given: every level, and a fixed redactor.
    var log: Log {
        Log(
            category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(0..<32)),
            now: { .distantPast }
        )
    }

    /// The entries written under `category`, in order.
    func written(under category: String) -> [Written] {
        sink.entries.filter { $0.category == category }.map(Written.init)
    }

    /// The entries the feed wrote, in order.
    var feedEntries: [Written] {
        written(under: "moderation-nostr.feed")
    }

    @Test("Every public type logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitModerationNostr")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /moderation-nostr(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Starting, following and taking labels log counts, and following anew is a change of state")
    func feedLogsCounts() async throws {
        let harness = FeedHarness(log: log)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        await harness.feed.follow([.item(Samples.contentID(Samples.bicycle), owner: nil)])
        let following = try await harness.relay.nextRequest(on: started.socket)

        started.socket.answer(following.id, with: [
            try FeedHarness.label(["approved", "held"], on: [.address(Samples.bicycle)]),
            try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 30)
        ])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .labels(Samples.contentID(Samples.bicycle)))
        #expect(await iterator.next() == .denyList)

        #expect(feedEntries == [
            Written(.debug, "No deny list kept yet"),
            Written(.info, "Starting with 0 denied"),
            Written(.debug, "Following the operator's labels with 1 filters"),
            Written(.debug, "Following 1 subjects, 0 of their identifiers unfollowable"),
            Written(.debug, "Following the operator's labels with 2 filters"),
            Written(.debug, "Ignored 1 labels outside the namespace or its vocabulary"),
            Written(.debug, "Caught up: 2 label events taken, 1 labels ignored"),
            Written(.debug, "Kept the deny list: 1 entries")
        ])
    }

    @Test("A relay's closing and the feed's asking again are warnings, the relay's reason by its code alone")
    func closingAndRetryAreWarnings() async throws {
        let harness = FeedHarness(log: log)
        let started = try await harness.started()

        started.socket.deliver(.closed(subscriptionID: started.id, reason: RelayReason("error: shutting down")))
        let clock = harness.relay.clock
        #expect(await eventually { !clock.pendingWaits.isEmpty })
        let wait = clock.pendingWaits.max() ?? .zero
        clock.advance(by: wait)
        _ = try await harness.relay.nextRequest(on: started.socket)
        let sink = sink
        #expect(await eventually { sink.entries.count >= 7 })

        #expect(feedEntries == [
            Written(.debug, "No deny list kept yet"),
            Written(.info, "Starting with 0 denied"),
            Written(.debug, "Following the operator's labels with 1 filters"),
            Written(.warning, "A relay closed the subscription: error"),
            Written(.debug, "Cut short by a relay's closing: removals stay read up to the same date"),
            Written(.warning, "The relays closed the subscription: asking again in \(wait)"),
            Written(.debug, "Following the operator's labels with 1 filters")
        ])
    }

    @Test("A label event of the operator's that labels nothing is a rejected input, and counted")
    func labelOfNothingIsAWarning() async throws {
        let harness = FeedHarness(log: log)
        let changes = await harness.feed.updates()
        let started = try await harness.started()
        let ofNothing = try UnsignedEvent(
            author: Samples.operatorKey.publicKey,
            kind: .label,
            tags: [Event.Tag("L", [Samples.namespace]), Event.Tag("l", ["removed", Samples.namespace])],
            content: "",
            createdAt: Samples.now.addingTimeInterval(-60)
        ).signed(with: Samples.operatorKey)

        started.socket.answer(started.id, with: [
            ofNothing, try FeedHarness.label(["removed"], on: [.address(Samples.lamp)], age: 30)
        ])
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == .denyList)

        #expect(feedEntries.suffix(3) == [
            Written(.warning, "Ignored a label event that labels nothing"),
            Written(.debug, "Caught up: 1 label events taken, 1 labels ignored"),
            Written(.debug, "Kept the deny list: 1 entries")
        ])
    }

    @Test("A data wipe logs what the feed removed, and a store that can't remove it as an error")
    func feedWipeLogs() async throws {
        let store = FaultInjectingFileStore()
        let harness = FeedHarness(store: store, log: log)
        var registry = Registry()
        harness.feed.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore())
        store.fail([.remove], with: CoreError.deviceLocked)

        _ = await wipe.run()
        store.stopFailing()
        _ = await wipe.resume()

        #expect(feedEntries == [
            Written(.debug, "No deny list kept yet"),
            Written(.error, "Couldn't remove what it kept, for a data wipe: CoreError.deviceLocked"),
            Written(.info, "Removed what it kept and stopped following, for a data wipe")
        ])
    }

    /// An entry as the tests compare it: its level and message.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let message: String

        init(_ level: LogLevel, _ message: String) {
            self.level = level
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.message)
        }

        var description: String {
            "\(level): \(message)"
        }
    }
}
