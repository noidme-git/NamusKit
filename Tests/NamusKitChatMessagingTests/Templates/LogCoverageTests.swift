import Foundation
import NamusKitChatMessaging
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitCoreTesting
import NamusKitMessaging
import NamusKitModeration
import NamusKitNotifications
import NamusKitSearch
import Testing

/// What the kit writes to its log: under its own categories, at the levels the kits use, and never a person, a
/// conversation or a message's words in the clear.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let chats: Chats

    init() throws {
        chats = try Chats()
    }

    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, now: chats.now.closure)
    }

    /// The entries the kit wrote under its own categories.
    var kitEntries: [LogEntry] {
        sink.entries.filter { $0.category.hasPrefix("chat-messaging") }
    }

    /// Whether no entry holds `text`.
    func noEntryHolds(_ text: String) -> Bool {
        !sink.entries.contains { $0.message.contains(text) }
    }

    @Test("The indexer writes what it indexes under chat-messaging.indexer, and never a message's words")
    func indexer() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        try await chats.receive("Secret gate code", in: zebra.id, from: Cast.zebra, id: "m1", at: 1)
        let index = SearchIndex(storage: .inMemory)
        try await index.save(SearchDocument(id: "message:old", kind: "message", body: "old", date: startDate))
        let indexer = MessageIndexer(store: chats.store, index: index, log: log)

        try await indexer.start()
        await indexer.stop()
        let levels = Set(kitEntries.filter { $0.category == "chat-messaging.indexer" }.map(\.level))
        #expect(levels.isSuperset(of: [.info, .notice, .debug]))
        #expect(noEntryHolds("Secret"))
        #expect(noEntryHolds(Cast.zebra.fingerprint.hexEncodedString()))
    }

    @Test("The inbox writes what it reads under chat-messaging.inbox, and never a name or a person")
    func inbox() async throws {
        let contacts = ContactStore(identity: Cast.you, files: InMemoryFileStore(), now: chats.now.closure)
        let contact = Contact(publicIdentity: Cast.zebra.publicIdentity, nickname: "Zed", dateAdded: startDate)
        try await contacts.save(contact)
        let membership = MemoryGroupMembership()
        membership.setMembers([Cast.you, Cast.zebra], of: "team")
        try await chats.store.save(Conversation(group: "team"))
        let inbox = MessengerInbox(
            messenger: chats.messenger,
            store: chats.store,
            contacts: contacts,
            groups: membership,
            you: Cast.you.fingerprint,
            mutes: MuteList(store: InMemoryFileStore(), now: chats.now.closure),
            blocks: BlockList(store: InMemoryBlockListStore(), clock: ManualClock(), now: chats.now.closure),
            files: InMemoryFileStore(),
            clock: ManualClock(),
            now: chats.now.closure,
            log: log
        )
        let run = Task { await inbox.run() }
        #expect(await eventually { inbox.model.hasLoaded })
        run.cancel()
        await run.value

        let entries = kitEntries.filter { $0.category == "chat-messaging.inbox" }
        #expect(entries.contains { $0.level == .debug && $0.message.hasPrefix("Named the rows") })
        let stopped = "Stopped following the contacts, the blocks and the groups"
        #expect(entries.contains { $0.level == .debug && $0.message == stopped })
        #expect(noEntryHolds("Zed"))
        #expect(noEntryHolds(Cast.zebra.fingerprint.hexEncodedString()))
        #expect(noEntryHolds("team"))
    }
}
