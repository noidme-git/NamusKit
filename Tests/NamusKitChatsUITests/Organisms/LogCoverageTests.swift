import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSearch
import NamusKitTesting
import Testing
@testable import NamusKitChatsUI

/// Every operation of this kit that reads or writes a store, changes what's shown, decides, or fails writes to the log
/// it's given: at the level docs/KITS.md sets, under the kit's categories, and never with a name, a message's words, a
/// draft, a folder's name, what was searched for, or a conversation in the clear.
///
/// The tests call people, groups and folders "zebra", and write and search for "zebra", and check that no message
/// shows that word or a run of hex digits as long as part of a fingerprint. They drive the inbox model, its file and
/// the indexer with in-memory stores, so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world: World
    let zebra = Cast.ana
    let stripes = Cast.ben

    init() throws {
        world = try World()
    }

    /// The token a conversation is written as.
    func token(_ id: Conversation.ID) -> String {
        world.redactor.redact(id)
    }

    /// A contact called Zebra, a conversation with them, a group of zebras, and an inbox started on them.
    func started(files: (any FileStore)? = nil, policy: InboxPolicy = InboxPolicy()) async throws
        -> (InboxModel, Conversation, Conversation) {
        try await world.addContact(zebra, named: "Zebra Stripe")
        let chat = try await world.direct(with: zebra)
        let herd = try await world.group("zebra-herd", with: [zebra, stripes], title: "Zebra herd")
        try await world.receive("zebra crossing", in: chat, from: zebra, at: 1)
        try await world.receive("zebra news", in: herd, from: stripes, at: 2)
        let inbox = world.inbox(files: files, policy: policy)
        await inbox.start()
        return (inbox, chat, herd)
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = world.sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// a name, words, or a run of hex digits as long as part of a fingerprint.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = world.sink.entries
        #expect(!entries.isEmpty, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values.flatMap(\.self))
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            #expect(!entry.message.lowercased().contains("zebra"), "\(entry.message)", sourceLocation: sourceLocation)
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(!showsIdentifier, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}

// MARK: - The inbox

extension LogCoverageTests {
    @Test func startingFollowingAndStoppingAreLogged() async throws {
        let (inbox, chat, herd) = try await started()
        await inbox.start()
        try await world.receive("zebra again", in: chat, from: zebra, at: 3)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 2 }
        try await world.contacts.update(zebra.fingerprint) { $0.nickname = "Zebra Mum" }
        await waitUntil { inbox.rows.contains { $0.summary.title == "Zebra Mum" } }
        try await world.send("zebra?", in: herd, at: 4, id: "mine")
        try await world.receive("zebra!", in: herd, from: stripes, at: 5, replyingTo: Sample.messageID("mine"))
        await waitUntil { inbox.rows.first?.summary.mentionsYou == true }
        inbox.stop()
        inbox.stop()

        expectEntry(.info, "chats-ui", "Started the inbox")
        expectEntry(.info, "chats-ui", "Listed 2 conversations")
        expectEntry(.debug, "chats-ui", "Following the stores already")
        expectEntry(.debug, "chats-ui", "Following the list of conversations")
        expectEntry(.debug, "chats-ui", "Following the contacts")
        expectEntry(.debug, "chats-ui", "Following the groups")
        expectEntry(.debug, "chats-ui", "The list of conversations changed: 2 conversations")
        expectEntry(.debug, "chats-ui", "The contacts changed: 1 contacts")
        expectEntry(.debug, "chats-ui", "Looked for replies to the person in 1 conversations: 1 have them")
        expectEntry(.info, "chats-ui", "Stopped the inbox")
        expectEntry(.debug, "chats-ui", "Not following the stores")
        expectNothingPersonal()
    }

    @Test func actionsAreLoggedWithTheirConversationRedacted() async throws {
        let (inbox, chat, herd) = try await started()
        try await inbox.pin(chat.id)
        try await inbox.pin(chat.id)
        await inbox.unpin(chat.id)
        await inbox.unpin(chat.id)
        try await inbox.mute(chat.id)
        try await inbox.unmute(chat.id)
        try await inbox.mute(herd.id, for: .seconds(3_600))
        try await inbox.archive(herd.id)
        try await inbox.unarchive(herd.id)
        try await inbox.markRead(chat.id)
        try await inbox.markUnread(chat.id)
        try await inbox.markUnread(chat.id)
        try await inbox.markAllRead()
        try await inbox.removeConversation(herd.id)

        let chatToken = token(chat.id)
        let herdToken = token(herd.id)
        expectEntry(.info, "chats-ui", "Pinned \(chatToken)")
        expectEntry(.debug, "chats-ui", "\(chatToken) is pinned already")
        expectEntry(.info, "chats-ui", "Unpinned \(chatToken)")
        expectEntry(.debug, "chats-ui", "\(chatToken) isn't pinned")
        expectEntry(.info, "chats-ui", "Muted \(chatToken) until it's unmuted")
        expectEntry(.info, "chats-ui", "Unmuted \(chatToken)")
        expectEntry(.info, "chats-ui", "Muted \(herdToken) for 3600.0 seconds")
        expectEntry(.debug, "chats-ui", "The next mute ends in")
        expectEntry(.info, "chats-ui", "Archived \(herdToken)")
        expectEntry(.info, "chats-ui", "Unarchived \(herdToken)")
        expectEntry(.info, "chats-ui", "Marked \(chatToken) read: 1 messages")
        expectEntry(.info, "chats-ui", "Marked \(chatToken) unread")
        expectEntry(.debug, "chats-ui", "\(chatToken) is marked unread already")
        expectEntry(.info, "chats-ui", "Marked 2 conversations read")
        expectEntry(.info, "chats-ui", "Removed \(herdToken)")
        expectEntry(.debug, "chats-ui.preferences", "Saved revision")
        expectNothingPersonal()
    }

    @Test func refusalsAreWarnings() async throws {
        let (inbox, chat, herd) = try await started(policy: InboxPolicy(maximumPinnedCount: 1))
        try await inbox.pin(chat.id)
        await #expect(throws: InboxError.pinLimitReached) { try await inbox.pin(herd.id) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.pin(.group("zebra-gone")) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.markRead(.group("zebra-gone")) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.mute(.group("zebra-gone")) }
        await #expect(throws: InboxError.invalidFolderName) { try await inbox.createFolder(named: " ") }
        await #expect(throws: InboxError.folderNotFound) { try await inbox.removeFolder(UUID()) }

        expectEntry(.warning, "chats-ui", "Didn't pin \(token(herd.id)): 1 conversations are pinned already")
        expectEntry(.warning, "chats-ui", "Couldn't pin \(token(.group("zebra-gone"))): there's no such conversation")
        expectEntry(.warning, "chats-ui", "Couldn't mark \(token(.group("zebra-gone"))) read")
        expectEntry(.warning, "chats-ui", "Couldn't mute \(token(.group("zebra-gone"))): there's no such conversation")
        expectEntry(.warning, "chats-ui", "Didn't make a folder: its name is empty")
        expectEntry(.warning, "chats-ui", "Couldn't remove folder")
        expectNothingPersonal()
    }

    @Test func foldersAreLoggedWithoutTheirNames() async throws {
        let (inbox, chat, herd) = try await started()
        let folder = try await inbox.createFolder(named: "Zebra folder", with: [chat.id])
        try await inbox.renameFolder(folder.id, to: "Zebra friends")
        try await inbox.addConversations([herd.id], to: folder.id)
        try await inbox.removeConversations([chat.id], from: folder.id)
        inbox.filter = .folder(folder.id)
        try await inbox.removeFolder(folder.id)
        await #expect(throws: InboxError.invalidFolderName) { try await inbox.renameFolder(folder.id, to: "") }

        let folderToken = world.redactor.redact(folder.id)
        expectEntry(.info, "chats-ui", "Made folder \(folderToken) of 1 conversations")
        expectEntry(.info, "chats-ui", "Renamed folder \(folderToken)")
        expectEntry(.info, "chats-ui", "Added 1 conversations to folder \(folderToken)")
        expectEntry(.info, "chats-ui", "Took 1 conversations out of folder \(folderToken)")
        expectEntry(.notice, "chats-ui", "Showing the folder filter")
        expectEntry(.info, "chats-ui", "Removed folder \(folderToken)")
        expectEntry(.notice, "chats-ui", "The folder shown, \(folderToken), is gone: showing all")
        expectEntry(.warning, "chats-ui", "Didn't rename folder \(folderToken): the name is empty")
        expectNothingPersonal()
    }

    @Test func whatTheScreenShowsIsLogged() async throws {
        let (inbox, chat, _) = try await started()
        inbox.filter = .unread
        inbox.filter = .unread
        inbox.filter = .folder(UUID())
        try await inbox.markUnread(chat.id)
        inbox.selection = chat.id
        inbox.selection = nil
        inbox.setPresence(.composing(.text), for: chat.id)
        inbox.setDraft("zebra draft", for: chat.id)
        inbox.setDraft(nil, for: chat.id)

        expectEntry(.notice, "chats-ui", "Showing the unread filter")
        expectEntry(.warning, "chats-ui", "Showing a folder that isn't there")
        expectEntry(.notice, "chats-ui", "Opened \(token(chat.id))")
        expectEntry(.debug, "chats-ui", "Took off the unread mark of \(token(chat.id)), as it opened")
        expectEntry(.debug, "chats-ui", "Closed the open conversation")
        expectEntry(.debug, "chats-ui", "The presence shown for \(token(chat.id)) changed")
        expectEntry(.debug, "chats-ui", "Set the draft shown for \(token(chat.id))")
        expectEntry(.debug, "chats-ui", "Cleared the draft shown for \(token(chat.id))")
        expectNothingPersonal()
    }

    @Test func mutesThatEndAreLogged() async throws {
        let (inbox, chat, _) = try await started()
        try await inbox.mute(chat.id, for: .seconds(60))
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        await waitUntil { inbox.rows.contains { $0.id == chat.id && !$0.summary.isMuted } }
        expectEntry(.info, "chats-ui", "The mute of \(token(chat.id)) ended")
        expectNothingPersonal()
    }

    @Test func searchesAreLoggedWithoutWhatWasTyped() async throws {
        let (inbox, _, _) = try await started()
        try await MessageIndexer(store: world.store, index: world.index).rebuild()
        inbox.searchText = "zebr"
        inbox.searchText = "zebra"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }
        inbox.searchText = ""

        expectEntry(.debug, "chats-ui.search", "2 conversations' names match what was typed")
        expectEntry(.info, "chats-ui.search", "Searched the messages: 2 found")
        expectEntry(.debug, "chats-ui.search", "The search ended")
        expectNothingPersonal()
    }
}

// MARK: - The preferences file

extension LogCoverageTests {
    @Test func aFileThatCantBeReadSaysSoOnceThenOnlyWhileDeveloping() async throws {
        let files = FaultInjectingFileStore()
        files.fail([.load], with: CoreError.deviceLocked)
        let (inbox, chat, _) = try await started(files: files)
        try await inbox.pin(chat.id)
        files.stopFailing()
        files.fail([.save], with: CoreError.outOfSpace)
        try await inbox.markUnread(chat.id)

        let reads = world.sink.entries.filter { $0.message.hasPrefix("Couldn't read the inbox's preferences") }
        #expect(reads.first?.level == .warning)
        #expect(reads.dropFirst().allSatisfy { $0.level == .debug })
        #expect(reads.count >= 2)
        expectEntry(.debug, "chats-ui", "Took in the saved preferences, with")
        expectEntry(.warning, "chats-ui.preferences", "Couldn't save the inbox's preferences")
        expectNothingPersonal()
    }

    @Test func filesThatArentPreferencesAreLogged() async throws {
        let malformed = InMemoryFileStore()
        try malformed.save(Data("zebra".utf8), to: "inbox")
        let newer = InMemoryFileStore()
        try newer.save(Data(#"{"version":9}"#.utf8), to: "inbox")
        let empty = InMemoryFileStore()

        #expect(await !PreferenceStore(files: empty, path: "inbox", log: world.log).save(InboxPreferences(), revision: 1))
        _ = await PreferenceStore(files: malformed, path: "inbox", log: world.log).load()
        let store = PreferenceStore(files: newer, path: "inbox", log: world.log)
        _ = await store.load()
        _ = await store.load()
        let fresh = PreferenceStore(files: empty, path: "inbox", log: world.log)
        _ = await fresh.load()
        _ = await fresh.save(InboxPreferences(), revision: 1)
        _ = await fresh.save(InboxPreferences(), revision: 1)

        expectEntry(.debug, "chats-ui.preferences", "Didn't save the inbox's preferences: the file wasn't read")
        expectEntry(.error, "chats-ui.preferences", "holds something else")
        expectEntry(.warning, "chats-ui.preferences", "A newer version saved the inbox's preferences")
        expectEntry(.debug, "chats-ui.preferences", "A newer version saved the inbox's preferences")
        expectEntry(.debug, "chats-ui.preferences", "No inbox preferences are saved yet")
        expectEntry(.debug, "chats-ui.preferences", "Saved revision 1")
        expectEntry(.debug, "chats-ui.preferences", "Skipped saving revision 1")
        expectNothingPersonal()
    }

    @Test func aDataWipeIsLogged() async throws {
        let (inbox, chat, _) = try await started()
        try await inbox.pin(chat.id)
        var registry = Registry()
        inbox.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let failing = FaultInjectingFileStore()
        failing.fail([.remove], with: CoreError.permissionDenied)
        await #expect(throws: CoreError.permissionDenied) {
            try await PreferenceStore(files: failing, path: "inbox", log: world.log).removeAll()
        }

        expectEntry(.info, "chats-ui", "Forgot the inbox's preferences")
        expectEntry(.info, "chats-ui.preferences", "Removed the inbox's preferences")
        expectEntry(.error, "chats-ui.preferences", "Couldn't remove the inbox's preferences")
        expectNothingPersonal()
    }
}

// MARK: - The indexer

extension LogCoverageTests {
    @Test func theIndexerLogsWhatItIndexes() async throws {
        let (_, chat, herd) = try await started()
        let indexer = MessageIndexer(store: world.store, index: world.index, log: world.log)
        await indexer.start()
        await indexer.start()
        try await indexer.rebuild()
        let message = Sample.incoming("zebra", in: chat.id, from: zebra, at: 9)
        await indexer.apply(.messagesSaved([message], in: chat.id))
        await indexer.apply(.messagesRemoved([message.id], from: chat.id))
        await indexer.apply(.conversationRemoved(herd.id))
        await indexer.apply(.allRemoved)
        await indexer.stop()
        await indexer.stop()

        expectEntry(.info, "chats-ui.indexer", "Started indexing messages as they change")
        expectEntry(.debug, "chats-ui.indexer", "Following the store already")
        expectEntry(.info, "chats-ui.indexer", "Rebuilt the index: 2 messages in 2 conversations")
        expectEntry(.debug, "chats-ui.indexer", "Indexed 1 messages of \(token(chat.id))")
        expectEntry(.debug, "chats-ui.indexer", "Took 1 removed messages of \(token(chat.id)) out of the index")
        expectEntry(.debug, "chats-ui.indexer", "Took the messages of removed conversation \(token(herd.id))")
        expectEntry(.info, "chats-ui.indexer", "Took every message out of the index")
        expectEntry(.info, "chats-ui.indexer", "Stopped indexing messages")
        expectEntry(.debug, "chats-ui.indexer", "Not following the store")
        expectNothingPersonal()
    }

    @Test func anIndexThatFailsIsLoggedAsAnError() async throws {
        let (_, chat, _) = try await started()
        // A file where the index's directory should be: the index can't be made there.
        let notADirectory = FileManager.default.temporaryDirectory.appending(path: "chats-ui-\(UUID().uuidString)")
        try Data().write(to: notADirectory)
        defer { try? FileManager.default.removeItem(at: notADirectory) }
        let index = SearchIndex(storage: .file(path: "index.sqlite", files: DiskFileStore(directory: notADirectory)))
        let indexer = MessageIndexer(store: world.store, index: index, log: world.log)

        await #expect(throws: (any Error).self) { try await indexer.rebuild() }
        await indexer.apply(.messagesSaved([Sample.incoming("zebra", in: chat.id, from: zebra, at: 9)], in: chat.id))

        expectEntry(.error, "chats-ui.indexer", "Couldn't rebuild the index after 0 messages")
        expectEntry(.error, "chats-ui.indexer", "Couldn't bring a change to the index")
        expectNothingPersonal()
    }
}

// MARK: - What logs, and what doesn't

extension LogCoverageTests {
    @Test("Every category is the kit's, or a part of it")
    func categoriesAreTheKits() {
        for category in LogCoverage.categories.values.flatMap(\.self) {
            #expect(category.wholeMatch(of: /chats-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every type that logs sets, in its sources, the categories the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (file, categories) in LogCoverage.categories {
            let source = try PublicTypes.sourceText(ofFile: file, inKit: "NamusKitChatsUI")
            for category in categories {
                #expect(source.contains(".category = \"\(category)\""), "\(file) doesn't write under \(category)")
            }
        }
    }

    @Test("Atoms and molecules are value code, which doesn't log")
    func valueCodeDoesntLog() throws {
        for file in try PublicTypes.sourceFiles(inKit: "NamusKitChatsUI", level: "Atoms")
            + PublicTypes.sourceFiles(inKit: "NamusKitChatsUI", level: "Molecules") {
            let source = try PublicTypes.sourceText(ofFile: file, inKit: "NamusKitChatsUI")
            let logs = source.contains(/\bLog\b|\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(!logs, "\(file) logs")
        }
    }

    @Test("Every public type either logs or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitChatsUI")
        let logging: Set = ["InboxModel", "MessageIndexer"]
        #expect(declared == logging.union(LogCoverage.silentTypes.keys))
    }
}

/// What this kit's logging covers: the files of the types that log, with the categories each writes under, and the
/// public types that don't, each with its reason.
enum LogCoverage {
    /// The source files, relative to the kit's sources, of the types that log, and the categories each writes under.
    static let categories: [String: [String]] = [
        "Organisms/InboxModel.swift": ["chats-ui", "chats-ui.search"],
        "Organisms/PreferenceStore.swift": ["chats-ui.preferences"],
        "Organisms/MessageIndexer.swift": ["chats-ui.indexer"],
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "InboxRow": "A value the model makes; the model logs a conversation by its ID, redacted.",
        "InboxFilter": "A value: the model logs the filter shown by its name, never a folder's.",
        "InboxFolder": "A value whose name is the person's: the model logs a folder by its ID, redacted.",
        "InboxPolicy": "A value of the app's choices, read by the model, which logs what they decide.",
        "InboxError": "A value: the error the model throws, after logging the refusal or the failure.",
        "MessagePreview": "Pure value code from a message, whose words are personal: never logged.",
        "InboxSearchResults": "A value: the model logs how many conversations and messages a search found.",
        "ConversationMatch": "A value of what a search found, whose name is personal.",
        "MessageMatch": "A value of what a search found, whose words are personal.",
    ]
}
