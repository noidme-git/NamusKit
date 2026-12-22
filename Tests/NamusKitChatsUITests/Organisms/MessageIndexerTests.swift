import Foundation
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSearch
import Testing
@testable import NamusKitChatsUI

/// The indexer keeps a search index in step with a message store: each change in, a rebuild of everything.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MessageIndexerTests {
    let world: World

    init() throws {
        world = try World()
    }

    var indexer: MessageIndexer {
        MessageIndexer(store: world.store, index: world.index, log: world.log)
    }

    /// The IDs of the messages the index finds for `text`.
    func found(_ text: String) async throws -> [String] {
        let query = SearchQuery(text, filter: MessageDocument.filter(), order: .newestFirst)
        let results = try await world.index.results(for: query)
        return results.compactMap { MessageDocument.ids(of: $0)?.message.rawValue }
    }

    @Test func aRebuildIndexesEveryMessageAndOnlyMessages() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let team = try await world.group("team", with: [Cast.ana, Cast.ben])
        try await world.receive("North gate at noon", in: ana, from: Cast.ana, at: 1, id: "a1")
        try await world.send("Gate code is 42", in: team, at: 2, id: "t1")
        try await world.receive("", in: team, from: Cast.ben, at: 3, id: "empty")
        try await world.index.save(SearchDocument(id: "note:1", kind: "note", body: "gate notes", date: testStart))

        try await indexer.rebuild()
        #expect(try await found("gate") == ["t1", "a1"])
        #expect(try await world.index.count(matching: MessageDocument.filter()) == 2)
        #expect(try await world.index.count() == 3, "The app's own document stays")
    }

    @Test func aRebuildReadsLongConversationsPageByPage() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let count = MessageIndexer.pageSize * 2 + 5
        for number in 0..<count {
            let seconds = TimeInterval(number)
            try await world.receive("word \(number)", in: ana, from: Cast.ana, at: seconds, id: "m\(number)")
        }
        try await indexer.rebuild()
        #expect(try await world.index.count(matching: MessageDocument.filter(in: [ana.id])) == count)
    }

    @Test func aRebuildReplacesWhatTheIndexHeld() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let stale = Sample.incoming("stale gate", in: ana.id, from: Cast.ana, at: 0, id: "stale")
        try await world.index.save(try #require(MessageDocument.document(for: stale)))
        try await world.receive("fresh gate", in: ana, from: Cast.ana, at: 1, id: "fresh")
        try await indexer.rebuild()
        #expect(try await found("gate") == ["fresh"])
    }

    // MARK: Changes during a rebuild

    /// An indexer over `history` whose rebuild is held with its first page read: what a change that comes now meets.
    func rebuildHeldWithAPageRead(_ history: ScriptedMessageHistory) async -> (MessageIndexer, Task<Void, any Error>) {
        let indexer = MessageIndexer(history: history, index: world.index, log: world.log)
        history.pageGate.arm()
        let rebuild = Task { try await indexer.rebuild() }
        await history.pageGate.waitForArrival()
        return (indexer, rebuild)
    }

    @Test func aMessageRemovedWhileARebuildSavesAPageReadBeforeStaysOut() async throws {
        let ana = try await world.direct(with: Cast.ana)
        try await world.receive("North gate", in: ana, from: Cast.ana, at: 1, id: "kept")
        let gone = try await world.receive("South gate", in: ana, from: Cast.ana, at: 2, id: "gone")
        let history = ScriptedMessageHistory(store: world.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        try await world.store.removeMessage(gone.id)
        await indexer.apply(.messagesRemoved([gone.id], from: ana.id))
        history.pageGate.open()
        try await rebuild.value
        #expect(try await found("gate") == ["kept"])
    }

    @Test func aMessageEditedWhileARebuildSavesAPageReadBeforeKeepsItsNewWords() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let message = try await world.receive("Meet at the gate", in: ana, from: Cast.ana, at: 1, id: "m1")
        let history = ScriptedMessageHistory(store: world.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        var edited = message
        edited.body.text = "Meet at the station"
        await indexer.apply(.messagesSaved([edited], in: ana.id))
        history.pageGate.open()
        try await rebuild.value
        #expect(try await found("gate").isEmpty)
        #expect(try await found("station") == ["m1"])
    }

    @Test func everythingRemovedWhileARebuildSavesAPageReadBeforeLeavesNoMessage() async throws {
        let ana = try await world.direct(with: Cast.ana)
        try await world.receive("North gate", in: ana, from: Cast.ana, at: 1, id: "a1")
        let history = ScriptedMessageHistory(store: world.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        try await world.store.removeAll()
        await indexer.apply(.allRemoved)
        history.pageGate.open()
        try await rebuild.value
        #expect(try await world.index.count(matching: MessageDocument.filter()) == 0)
    }

    @Test func aChangeThatCameWhileARebuildReadAPageReachesTheIndexWhenTheReadFails() async throws {
        let ana = try await world.direct(with: Cast.ana)
        try await world.receive("North gate", in: ana, from: Cast.ana, at: 1, id: "a1")
        let history = ScriptedMessageHistory(store: world.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        let arrived = Sample.incoming("South gate", in: ana.id, from: Cast.ana, at: 2, id: "a2")
        await indexer.apply(.messagesSaved([arrived], in: ana.id))
        history.failPages()
        history.pageGate.open()
        await #expect(throws: ScriptedFailure.self) { try await rebuild.value }
        #expect(try await found("gate") == ["a2"])
    }

    @Test func savedMessagesAreIndexedAndEmptiedOnesTakenOut() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let indexer = indexer
        let message = Sample.incoming("Meet at the gate", in: ana.id, from: Cast.ana, at: 1, id: "m1")
        await indexer.apply(.messagesSaved([message], in: ana.id))
        #expect(try await found("gate") == ["m1"])

        var edited = message
        edited.body.text = "Meet at the station"
        await indexer.apply(.messagesSaved([edited], in: ana.id))
        #expect(try await found("gate").isEmpty)
        #expect(try await found("station") == ["m1"])

        var deleted = edited
        deleted.isDeleted = true
        deleted.body.text = ""
        await indexer.apply(.messagesSaved([deleted], in: ana.id))
        #expect(try await world.index.count() == 0)
    }

    @Test func removalsTakeMessagesOut() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let indexer = indexer
        let messages = [
            Sample.incoming("gate one", in: ana.id, from: Cast.ana, at: 1, id: "a1"),
            Sample.incoming("gate two", in: ana.id, from: Cast.ana, at: 2, id: "a2")
        ]
        await indexer.apply(.messagesSaved(messages, in: ana.id))
        let three = Sample.incoming("gate three", in: ben.id, from: Cast.ben, at: 3, id: "b1")
        await indexer.apply(.messagesSaved([three], in: ben.id))

        await indexer.apply(.messagesRemoved([Sample.messageID("a1")], from: ana.id))
        #expect(try await found("gate") == ["b1", "a2"])
        await indexer.apply(.conversationRemoved(ben.id))
        #expect(try await found("gate") == ["a2"])
        await indexer.apply(.conversationSaved(ana))
        #expect(try await found("gate") == ["a2"])
        await indexer.apply(.allRemoved)
        #expect(try await world.index.count() == 0)
    }

    @Test func startingFollowsTheStoreUntilStopped() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let indexer = indexer
        await indexer.start()
        await indexer.start()
        try await world.receive("Followed gate", in: ana, from: Cast.ana, at: 1, id: "f1")
        #expect(await eventually { (try? await found("gate")) == ["f1"] })

        await indexer.stop()
        await indexer.stop()
        // The stop waited for the follow task to end, so nothing is left to index what comes after it.
        try await world.receive("Unfollowed gate", in: ana, from: Cast.ana, at: 2, id: "u1")
        #expect(try await found("gate") == ["f1"])
    }

    @Test func startsAtOnceFollowTheStoreOnceAndIndexEachChangeOnce() async throws {
        let clock = world.clock
        let store = try MessageStore(location: .inMemory, now: { clock.date }, log: world.log)
        let chat = Conversation(with: Cast.ana)
        try await store.save(chat)
        let indexer = MessageIndexer(store: store, index: world.index, log: world.log)
        async let first: Void = indexer.start()
        async let second: Void = indexer.start()
        _ = await (first, second)

        let streams = world.sink.entries.filter {
            $0.category == "messaging.store" && $0.message.hasPrefix("Started a stream of every change")
        }
        #expect(streams.count == 1)
        try await store.add(Sample.incoming("Once gate", in: chat.id, from: Cast.ana, at: 1, id: "o1"))
        #expect(await eventually { (try? await found("gate")) == ["o1"] })
        await indexer.stop()
        let indexed = world.sink.entries.filter { $0.message.hasPrefix("Indexed 1 messages of") }
        #expect(indexed.count == 1)
    }
}

/// Waits, without sleeping, until `condition` holds: it lets other tasks run between checks, up to a bound.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<100_000 {
        if await condition() {
            return true
        }
        await Task.yield()
    }
    return await condition()
}
