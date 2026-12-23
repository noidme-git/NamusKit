import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitMessaging
import NamusKitSearch
import Testing
@testable import NamusKitChatMessaging

/// The indexer keeps a search index in step with a message store: each change in, a rebuild of everything, and an
/// index an earlier version wrote rebuilt once.
@Suite(.timeLimit(.minutes(1)))
struct MessageIndexerTests {
    let sink = InMemoryLogSink()
    let chats: Chats
    let index = SearchIndex(storage: .inMemory)

    init() throws {
        chats = try Chats()
    }

    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, now: chats.now.closure)
    }

    var indexer: MessageIndexer {
        MessageIndexer(store: chats.store, index: index, log: log)
    }

    /// The words of the messages the index finds for `text`, newest first.
    func found(_ text: String) async throws -> [String] {
        let query = SearchQuery(text, filter: MessageDocument.filter(), order: .newestFirst)
        return try await index.results(for: query).compactMap { result in
            MessageDocument.key(of: result).map(\.id.rawValue)
        }
    }

    /// The keys of the messages the index finds for `text`, newest first.
    func foundKeys(_ text: String) async throws -> [MessageRecord.Key] {
        let query = SearchQuery(text, filter: MessageDocument.filter(), order: .newestFirst)
        return try await index.results(for: query).compactMap(MessageDocument.key(of:))
    }

    @Test("A rebuild indexes every message with something to find, and leaves the app's own documents")
    func aRebuildIndexesEveryMessageAndOnlyMessages() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let yak = try await chats.conversation(with: Cast.yak)
        try await chats.receive("North gate at noon", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        try await chats.receive("Gate code is 42", in: yak.id, from: Cast.yak, id: "y1", at: 2)
        try await chats.receive(" ", in: yak.id, from: Cast.yak, id: "blank", at: 3)
        try await index.save(SearchDocument(id: "note:1", kind: "note", body: "gate notes", date: startDate))

        try await indexer.rebuild()
        #expect(try await found("gate") == ["y1", "z1"])
        #expect(try await index.count(matching: MessageDocument.filter()) == 2)
        #expect(try await index.count() == 3, "The app's own document stays")
    }

    @Test("A rebuild reads a long conversation page by page")
    func aRebuildReadsLongConversationsPageByPage() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let count = MessageIndexer.pageSize * 2 + 5
        for number in 0..<count {
            let seconds = Double(number)
            try await chats.receive("word \(number)", in: zebra.id, from: Cast.zebra, id: "m\(number)", at: seconds)
        }
        try await indexer.rebuild()
        let filter = MessageDocument.filter(in: [ConversationRecord.ID(zebra.id)])
        #expect(try await index.count(matching: filter) == count)
    }

    @Test("Two people who use one message identifier in a conversation are indexed apart")
    func twoAuthorsOneIDIndexedApart() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let theirs = try await chats.receive("Gate at noon", in: zebra.id, from: Cast.zebra, id: "same", at: 1)
        let ours = try await chats.receive("Gate at one", in: zebra.id, from: Cast.you, id: "same", at: 2)

        try await indexer.rebuild()
        #expect(try await foundKeys("gate") == [MessageRecord.Key(ours.key), MessageRecord.Key(theirs.key)])

        let indexer = indexer
        await indexer.apply(.messagesRemoved([theirs.key], from: zebra.id))
        #expect(try await foundKeys("gate") == [MessageRecord.Key(ours.key)])
    }

    @Test("Documents an earlier version wrote are taken out and the index rebuilt once, as the indexer starts")
    func oldDocumentsRebuiltOnce() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("Gate at noon", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        try await index.save(SearchDocument(id: "message:old", kind: "message", body: "gate", date: startDate))

        let first = indexer
        try await first.start()
        await first.stop()
        #expect(try await index.count(matching: .kind("message")) == 0)
        #expect(try await found("gate") == ["z1"])

        let second = indexer
        try await second.start()
        await second.stop()
        let rebuilds = sink.entries.filter { $0.message.hasPrefix("Rebuilt the index") }
        #expect(rebuilds.count == 1)
        #expect(rebuilds.first?.category == "chat-messaging.indexer")
    }

    @Test("A rebuild of the earlier documents that fails leaves them, so the next start rebuilds")
    func aFailedRebuildOfEarlierDocumentsIsTriedAgainAtTheNextStart() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("Gate at noon", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        try await index.save(SearchDocument(id: "message:old", kind: "message", body: "gate", date: startDate))
        let history = ScriptedMessageHistory(store: chats.store)

        history.failPages()
        let first = MessageIndexer(history: history, index: index, log: log)
        await #expect(throws: ScriptedFailure.self) { try await first.start() }
        await first.stop()

        history.failPages(false)
        let second = MessageIndexer(history: history, index: index, log: log)
        try await second.start()
        await second.stop()
        #expect(try await index.count(matching: .kind("message")) == 0)
        #expect(try await found("gate") == ["z1"])
    }

    @Test("A rebuild replaces the message documents the index held")
    func aRebuildReplacesWhatTheIndexHeld() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let stale = Message(
            id: try #require(Message.ID(rawValue: "stale")),
            conversationID: zebra.id,
            author: Cast.zebra.fingerprint,
            direction: .incoming,
            sentDate: startDate,
            body: Message.Body(text: "stale gate")
        )
        let staleRecord = MessageRecord(stale, offerKind: Message.Offer.defaultKind)
        try await index.save(try #require(MessageDocument.document(for: staleRecord)))
        try await chats.receive("fresh gate", in: zebra.id, from: Cast.zebra, id: "fresh", at: 1)

        try await indexer.rebuild()
        #expect(try await found("gate") == ["fresh"])
    }

    @Test("A saved message is indexed, its edit indexed again, and a deleted one taken out")
    func savedMessagesAreIndexedAndEmptiedOnesTakenOut() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let indexer = indexer
        var message = try await chats.receive("Meet at the gate", in: zebra.id, from: Cast.zebra, id: "m1", at: 1)
        await indexer.apply(.messagesSaved([message], in: zebra.id))
        #expect(try await found("gate") == ["m1"])

        message.body.text = "Meet at the station"
        await indexer.apply(.messagesSaved([message], in: zebra.id))
        #expect(try await found("gate").isEmpty)
        #expect(try await found("station") == ["m1"])

        message.isDeleted = true
        message.body.text = ""
        await indexer.apply(.messagesSaved([message], in: zebra.id))
        #expect(try await index.count() == 0)
    }

    @Test("Removals by key, a conversation's and everything take documents out")
    func removalsTakeMessagesOut() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let yak = try await chats.conversation(with: Cast.yak)
        let one = try await chats.receive("gate one", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        let two = try await chats.receive("gate two", in: zebra.id, from: Cast.zebra, id: "z2", at: 2)
        let three = try await chats.receive("gate three", in: yak.id, from: Cast.yak, id: "y1", at: 3)
        let indexer = indexer
        await indexer.apply(.messagesSaved([one, two], in: zebra.id))
        await indexer.apply(.messagesSaved([three], in: yak.id))

        await indexer.apply(.messagesRemoved([one.key], from: zebra.id))
        #expect(try await found("gate") == ["y1", "z2"])
        await indexer.apply(.conversationRemoved(yak.id))
        #expect(try await found("gate") == ["z2"])
        await indexer.apply(.allRemoved)
        #expect(try await index.count() == 0)
    }

    // MARK: Changes during a rebuild

    /// An indexer over `history` whose rebuild is held with its first page read: what a change that comes now meets.
    func rebuildHeldWithAPageRead(_ history: ScriptedMessageHistory) async -> (MessageIndexer, Task<Void, any Error>) {
        let indexer = MessageIndexer(history: history, index: index, log: log)
        history.pageGate.arm()
        let rebuild = Task { try await indexer.rebuild() }
        await history.pageGate.waitForArrival()
        return (indexer, rebuild)
    }

    @Test("A message removed while a rebuild saves a page read before it stays out")
    func aMessageRemovedWhileARebuildSavesAPageReadBeforeStaysOut() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("North gate", in: zebra.id, from: Cast.zebra, id: "kept", at: 1)
        let gone = try await chats.receive("South gate", in: zebra.id, from: Cast.zebra, id: "gone", at: 2)
        let history = ScriptedMessageHistory(store: chats.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        try await chats.store.removeMessage(gone.key)
        await indexer.apply(.messagesRemoved([gone.key], from: zebra.id))
        history.pageGate.open()
        try await rebuild.value
        #expect(try await found("gate") == ["kept"])
    }

    @Test("A message edited while a rebuild saves a page read before it keeps its new words")
    func aMessageEditedWhileARebuildSavesAPageReadBeforeKeepsItsNewWords() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let message = try await chats.receive("Meet at the gate", in: zebra.id, from: Cast.zebra, id: "m1", at: 1)
        let history = ScriptedMessageHistory(store: chats.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        var edited = message
        edited.body.text = "Meet at the station"
        await indexer.apply(.messagesSaved([edited], in: zebra.id))
        history.pageGate.open()
        try await rebuild.value
        #expect(try await found("gate").isEmpty)
        #expect(try await found("station") == ["m1"])
    }

    @Test("Everything removed while a rebuild saves a page read before it leaves no message")
    func everythingRemovedWhileARebuildSavesAPageReadBeforeLeavesNoMessage() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("North gate", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        let history = ScriptedMessageHistory(store: chats.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        try await chats.store.removeAll()
        await indexer.apply(.allRemoved)
        history.pageGate.open()
        try await rebuild.value
        #expect(try await index.count(matching: MessageDocument.filter()) == 0)
    }

    @Test("A change that came while a rebuild read a page reaches the index when the read fails")
    func aChangeThatCameWhileARebuildReadAPageReachesTheIndexWhenTheReadFails() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("North gate", in: zebra.id, from: Cast.zebra, id: "z1", at: 1)
        let history = ScriptedMessageHistory(store: chats.store)
        let (indexer, rebuild) = await rebuildHeldWithAPageRead(history)

        let arrived = Message(
            id: try #require(Message.ID(rawValue: "z2")),
            conversationID: zebra.id,
            author: Cast.zebra.fingerprint,
            direction: .incoming,
            sentDate: at(2),
            body: Message.Body(text: "South gate")
        )
        await indexer.apply(.messagesSaved([arrived], in: zebra.id))
        history.failPages()
        history.pageGate.open()
        await #expect(throws: ScriptedFailure.self) { try await rebuild.value }
        #expect(try await found("gate") == ["z2"])
    }

    @Test("Starting follows the store until stopped, and a second start or stop does nothing")
    func startingFollowsTheStoreUntilStopped() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let indexer = indexer
        try await indexer.start()
        try await indexer.start()
        try await chats.receive("Followed gate", in: zebra.id, from: Cast.zebra, id: "f1", at: 1)
        #expect(await eventually { (try? await found("gate")) == ["f1"] })

        await indexer.stop()
        await indexer.stop()
        try await chats.receive("Unfollowed gate", in: zebra.id, from: Cast.zebra, id: "u1", at: 2)
        #expect(try await found("gate") == ["f1"])
    }

    @Test("Starts at once follow the store once, and index each change once")
    func startsAtOnceFollowTheStoreOnceAndIndexEachChangeOnce() async throws {
        let chats = try Chats(log: log)
        let zebra = try await chats.conversation(with: Cast.zebra)
        let indexer = MessageIndexer(store: chats.store, index: index, log: log)
        async let first: Void = indexer.start()
        async let second: Void = indexer.start()
        _ = try await (first, second)

        let streams = sink.entries.filter {
            $0.category == "messaging.store" && $0.message.hasPrefix("Started a stream of every change")
        }
        #expect(streams.count == 1)
        try await chats.receive("Once gate", in: zebra.id, from: Cast.zebra, id: "o1", at: 1)
        #expect(await eventually { (try? await found("gate")) == ["o1"] })
        await indexer.stop()
        let indexed = sink.entries.filter { $0.message.hasPrefix("Indexed 1 messages of") }
        #expect(indexed.count == 1)
    }
}
