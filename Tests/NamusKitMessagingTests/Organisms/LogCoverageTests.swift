import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

/// Every operation in this kit that reads or writes the history, sends or takes in what people send, decides what to
/// do with it, or fails writes to the log it's given: at the level docs/KITS.md sets, under "messaging" or
/// "messaging.store", and never with a message's text, a reaction, a group's name or an identifier in the clear.
///
/// The tests write "zebra" into every text, reaction and group name, and check that no message shows that word or a
/// run of hex digits as long as part of an identifier or a fingerprint. They drive ``MessageStore`` and ``Messenger``,
/// so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let now = TestNow()

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }
}

// MARK: - The store

extension LogCoverageTests {
    @Test func aStoreLogsWhatItKeepsAndReads() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let person = Identity().publicIdentity
        let chat = Conversation(with: person)
        let id = chat.id
        try await store.save(chat)
        _ = try await store.loadConversation(id)
        _ = try await store.loadSummaries()
        let message = storedMessage("zebra one", in: id, author: person.fingerprint)
        try await store.add(message)
        try await store.add(message)
        try await store.save(message)
        _ = try await store.loadMessage(message.key)
        _ = try await store.loadMessages([message.id], in: id)
        _ = try await store.loadMessages(in: id, limit: 10)
        _ = try await store.loadMessages(in: id, after: message.key, limit: 10)
        _ = try await store.loadMessages(in: id, since: startDate, limit: 10)
        _ = try await store.loadMessages(in: id, since: startDate, limit: 0)
        _ = try await store.unreadCount(in: id)
        _ = try await store.unreadCount()
        try await store.markRead(through: message.key)
        // From a sender whose clock is behind: filed after the message before it.
        let late = storedMessage("zebra late", in: id, author: person.fingerprint, sentAt: -5)
        try await store.add(late)

        let category = "messaging.store"
        let chatToken = token(id)
        let messageToken = token(message.id)
        expectEntry(.info, category, "Opened a new history in memory")
        expectEntry(.debug, category, """
            Saved conversation \(chatToken): muted false, archived false, a request false
            """)
        expectEntry(.debug, category, "Loaded conversation \(chatToken): found true")
        expectEntry(.debug, category, "Listed 1 conversations, archived ones too true")
        expectEntry(.debug, category, "Added message \(messageToken) to \(chatToken)")
        expectEntry(.debug, category, "Message \(messageToken) is here already: the copy is dropped")
        expectEntry(.debug, category, "Saved message \(messageToken) in \(chatToken)")
        expectEntry(.debug, category, "Loaded message \(messageToken): found true")
        expectEntry(.debug, category, "Loaded 1 messages of \(chatToken) for 1 identifiers")
        expectEntry(.debug, category, "Loaded 1 messages of \(chatToken), 10 at most, before one: false")
        expectEntry(.debug, category, "Loaded 0 messages of \(chatToken) after one, 10 at most")
        expectEntry(.debug, category, "Loaded 1 messages of \(chatToken) from a date, 10 at most")
        expectEntry(.debug, category, "Asked for a page of no messages of \(chatToken)")
        expectEntry(.debug, category, "1 unread in \(chatToken)")
        expectEntry(.debug, category, "1 unread in every conversation, muted ones too true")
        expectEntry(.debug, category, "Marked 1 messages of \(chatToken) read, through \(messageToken)")
        expectEntry(.debug, category, """
            Filed \(token(late.id)) after its conversation's latest, 5s behind its sender's time
            """)
        expectNothingPersonal()
    }

    @Test func aStoreLogsAChangeToAConversationAndOneThatLeavesItAsItWas() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let chat = Conversation(with: Identity().publicIdentity)
        try await store.save(chat)
        try await store.updateConversation(chat.id) { conversation in
            conversation.title = "zebra"
            conversation.isMuted = true
        }
        try await store.updateConversation(chat.id) { $0.isMuted = true }

        let category = "messaging.store"
        expectEntry(.debug, category, """
            Updated conversation \(token(chat.id)): muted true, archived false, a request false
            """)
        expectEntry(.debug, category, "The change left conversation \(token(chat.id)) as it was: nothing saved")
        expectNothingPersonal()
    }

    @Test func aStoreLogsWhatItRemoves() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let person = Identity().publicIdentity
        let id = Conversation(with: person).id
        try await store.save(Conversation(with: person))
        let message = storedMessage("zebra one", in: id, author: person.fingerprint)
        try await store.add(message)
        try await store.removeMessage(message.key)
        try await store.removeMessage(message.key)
        try await store.add(message)
        try await store.add(storedMessage("zebra two", in: id, author: person.fingerprint))
        try await store.removeMessages(before: at(10), in: id)
        try await store.removeMessages(before: at(10))
        try await store.removeConversation(id)
        try await store.removeConversation(id)
        try await store.removeAll()
        var registry = Registry()
        store.register(into: &registry)

        let category = "messaging.store"
        let chatToken = token(id)
        let messageToken = token(message.id)
        expectEntry(.info, category, "Removed message \(messageToken) from \(chatToken)")
        expectEntry(.debug, category, "Held no message \(messageToken): nothing removed")
        let staysOut = "was removed here, past retention or too old to tell: it stays out"
        expectEntry(.debug, category, "Message \(messageToken) \(staysOut)")
        expectEntry(.info, category, "Removed 1 messages of \(chatToken) by retention")
        expectEntry(.info, category, "Removed 0 messages of 0 conversations by retention")
        expectEntry(.info, category, "Removed conversation \(chatToken) and its 0 messages")
        expectEntry(.debug, category, "Held no conversation \(chatToken): removed 0 messages")
        expectEntry(.info, category, "Removed every conversation and message")
        expectEntry(.debug, category, "Added the step that removes every message to the registry")
        expectNothingPersonal()
    }

    @Test func aStoreLogsItsStreams() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let chat = Conversation(with: Identity().publicIdentity)
        var lists = await store.summaryUpdates().makeAsyncIterator()
        _ = await lists.next()
        _ = await store.updates()
        _ = await store.updates(in: chat.id)
        // Streams end on the store's own queue, after the test let them go.
        await sink.waitForEntry { $0.message == "A stream of changes ended: 0 open" }
        try await store.save(chat)
        #expect(await lists.next()?.count == 1)
        await sink.waitForEntry { $0.message.hasPrefix("Sent the list of conversations") }

        let category = "messaging.store"
        expectEntry(.debug, category, "Started a stream of the list of conversations: 1 open")
        expectEntry(.debug, category, "Started a stream of every change: 1 open")
        expectEntry(.debug, category, "Started a stream of the changes to \(token(chat.id))")
        expectEntry(.debug, category, "Sent the list of conversations to 1 streams")
        expectNothingPersonal()
    }

    @Test func aStoreLogsWhatItTurnsDownAsAWarningAndAFailureAsAnError() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure, log: log)
        let person = Identity().publicIdentity
        let chat = Conversation(with: person)
        try await store.save(chat)
        let invalid = Conversation(group: "")
        let elsewhere = Conversation.ID.group("zebra-elsewhere")
        let stray = storedMessage("zebra", in: elsewhere, author: person.fingerprint)
        let unknown = Message.ID().key(in: chat.id, by: person.fingerprint)

        await #expect(throws: MessagingError.invalidConversation) { try await store.save(invalid) }
        await #expect(throws: MessagingError.conversationNotFound) { try await store.add(stray) }
        await #expect(throws: MessagingError.conversationNotFound) { try await store.save(stray) }
        await #expect(throws: MessagingError.conversationNotFound) {
            try await store.updateConversation(elsewhere) { $0.isMuted = true }
        }
        await #expect(throws: MessagingError.messageNotFound) {
            try await store.loadMessages(in: chat.id, before: unknown, limit: 10)
        }
        await #expect(throws: MessagingError.messageNotFound) {
            try await store.markRead(through: unknown)
        }
        let nowhere = URL(filePath: "/zebra-nowhere-\(UUID().uuidString)/messages.sqlite")
        #expect(throws: MessagingError.self) { try MessageStore(location: .file(nowhere), log: log) }

        let category = "messaging.store"
        expectEntry(.warning, category, """
            Couldn't save conversation \(token(invalid.id)): MessagingError.invalidConversation
            """)
        expectEntry(.warning, category, "Couldn't add message \(token(stray.id)): MessagingError.conversationNotFound")
        expectEntry(.warning, category, "Couldn't save message \(token(stray.id)): MessagingError.conversationNotFound")
        expectEntry(.warning, category, """
            Couldn't update conversation \(token(elsewhere)): MessagingError.conversationNotFound
            """)
        expectEntry(.warning, category, "Couldn't load a page of \(token(chat.id)): MessagingError.messageNotFound")
        expectEntry(.warning, category, """
            Couldn't mark as read the messages of \(token(chat.id)): MessagingError.messageNotFound
            """)
        expectEntry(.error, category, "Couldn't open the history in a file: MessagingError.storageFailed")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMessaging")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /messaging(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Messenger": "messaging",
        "MessageStore": "messaging.store"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Conversation": "A value whose title is personal: logged only by its identifier, redacted.",
        "ConversationSummary": "A value: the store logs how many it lists.",
        "Message": "A value whose text is personal: logged only by its identifier, redacted.",
        "Reaction": "A value whose emoji is personal: never logged.",
        "ReceiptPolicy": "A value: the messenger logs it as a notice when the app changes it.",
        "SenderDecision": "A value: the messenger logs what it does with each decision.",
        "MessagingError": "A value: the error this kit throws, which the store and the messenger log by its case.",
        "GroupMembership": "A protocol: the messenger logs what it does with each group it reads, redacted.",
        "GroupStoreMembership": "Reads NamusKitGroups' store, which logs what it can't read under its own category.",
        "ConversationFiling": "A value: the messenger logs, as a flag, whether what it starts is about a subject."
    ]
}
