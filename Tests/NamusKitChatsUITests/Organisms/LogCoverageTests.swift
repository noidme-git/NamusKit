import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitSearch
import SwiftUI
import Testing
@testable import NamusKitChatsUI

/// Every operation of this kit that reads or writes a store, changes what's shown, decides, or fails writes to the log
/// it's given: at the level docs/KITS.md sets, under the kit's categories, and never with a name, a message's words, a
/// draft, a folder's name, what was searched for, or a conversation in the clear.
///
/// The tests call people, groups and folders "zebra", and write and search for "zebra", and check that no message
/// shows that word or a run of hex digits as long as part of a key. They drive the inbox model, its file and its
/// search with in-memory stores, so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world = World()
    let zebra = Cast.ana
    let stripes = Cast.ben

    /// The token a conversation is written as.
    func token(_ id: ConversationRecord.ID) -> String {
        world.redactor.redact(id)
    }

    /// A contact called Zebra, a conversation with them, a group of zebras, and an inbox started on them: on the
    /// world's service and index, or on a scripted search over the index.
    func started(
        files: (any FileStore)? = nil,
        policy: InboxPolicy = InboxPolicy(),
        search: ScriptedMessageSearch? = nil
    ) async throws -> StartedInbox {
        world.addContact(zebra, named: "Zebra Stripe")
        let chat = world.direct(with: zebra)
        let herd = world.group("zebra-herd", with: [zebra, stripes], title: "Zebra herd")
        try await world.receive("zebra crossing", in: chat, from: zebra, at: 1)
        try await world.receive("zebra news", in: herd, from: stripes, at: 2)
        let inbox = world.inbox(search: search, files: files, policy: policy)
        await inbox.start()
        return StartedInbox(inbox: inbox, first: chat, second: herd)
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
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// a name, words, or a run of hex digits as long as part of a key.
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
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
        await inbox.start()
        try await world.receive("zebra again", in: chat, from: zebra, at: 3)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 2 })
        world.addContact(zebra, named: "Zebra Mum")
        world.directory.groups = [:]
        inbox.directory = world.directory
        #expect(inbox.rows.contains { $0.summary.title == "Zebra Mum" })
        try await world.send("zebra?", in: herd, at: 4, id: "mine")
        try await world.receive("zebra!", in: herd, from: stripes, at: 5, replyingTo: Sample.messageID("mine"))
        #expect(await eventually { inbox.rows.first?.summary.mentionsYou == true })
        inbox.stop()
        inbox.stop()

        expectEntry(.info, "chats-ui", "Started the inbox")
        expectEntry(.info, "chats-ui", "Listed 2 conversations")
        expectEntry(.debug, "chats-ui", "Following the service already: the start does nothing")
        expectEntry(.debug, "chats-ui", "Following the list of conversations")
        expectEntry(.debug, "chats-ui", "The list of conversations changed: 2 conversations")
        expectEntry(.debug, "chats-ui", "The directory changed")
        expectEntry(.debug, "chats-ui", "Looked for replies to the person in 1 conversations: 1 have them")
        expectEntry(.debug, "chats-ui", "1 group conversations have no group in the directory, so they show by their")
        expectEntry(.info, "chats-ui", "Stopped the inbox")
        expectEntry(.debug, "chats-ui", "Not following the service: the stop does nothing")
        expectNothingPersonal()
    }

    @Test func actionsAreLoggedWithTheirConversationRedacted() async throws {
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
        try await inbox.pin(chat.id)
        try await inbox.pin(chat.id)
        await inbox.unpin(chat.id)
        await inbox.unpin(chat.id)
        try await inbox.mute(chat.id)
        try await inbox.unmute(chat.id)
        try await inbox.pin(herd.id)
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
        expectEntry(.info, "chats-ui", "Muted \(chatToken)")
        expectEntry(.info, "chats-ui", "Unmuted \(chatToken)")
        expectEntry(.info, "chats-ui", "Archived \(herdToken)")
        expectEntry(.debug, "chats-ui", "Took the pins off 1 archived conversations")
        expectEntry(.info, "chats-ui", "Unarchived \(herdToken)")
        expectEntry(.info, "chats-ui", "Marked \(chatToken) read: 1 messages")
        expectEntry(.info, "chats-ui", "Marked \(chatToken) unread")
        expectEntry(.debug, "chats-ui", "\(chatToken) is marked unread already")
        expectEntry(.info, "chats-ui", "Marked 2 conversations read")
        expectEntry(.info, "chats-ui", "Removed \(herdToken)")
        expectEntry(.debug, "chats-ui.preferences", "Saved revision")
        expectNothingPersonal()
    }

    @Test func pinsPastTheLimitAreLoggedAsTheyComeOff() async throws {
        let scene = try await started(policy: InboxPolicy(maximumPinnedCount: 1))
        let inbox = scene.inbox
        try await inbox.pin(scene.first.id)
        world.directory.setBlocked(true, zebra)
        inbox.directory = world.directory
        try await inbox.pin(scene.second.id)
        world.directory.setBlocked(false, zebra)
        inbox.directory = world.directory
        world.store.remove(scene.second.id)
        #expect(await eventually { !inbox.rows.contains { $0.id == scene.second.id } })

        expectEntry(.notice, "chats-ui", "Took the pins off 1 conversations past the limit of 1, keeping the latest")
        expectEntry(.debug, "chats-ui", "Forgot the preferences of conversations that are gone")
        expectNothingPersonal()
    }

    @Test func refusalsAreWarnings() async throws {
        let scene = try await started(policy: InboxPolicy(maximumPinnedCount: 1))
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
        try await inbox.pin(chat.id)
        await #expect(throws: InboxError.pinLimitReached) { try await inbox.pin(herd.id) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.pin(.group("zebra-gone")) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.markRead(.group("zebra-gone")) }
        await #expect(throws: InboxError.conversationNotFound) { try await inbox.mute(.group("zebra-gone")) }
        try await inbox.archive(herd.id)
        try await inbox.pin(herd.id)
        await #expect(throws: InboxError.invalidFolderName) { try await inbox.createFolder(named: " ") }
        await #expect(throws: InboxError.folderNotFound) { try await inbox.removeFolder(UUID()) }

        expectEntry(.warning, "chats-ui", "Didn't pin \(token(herd.id)): 1 conversations are pinned already")
        expectEntry(.warning, "chats-ui", "Couldn't pin \(token(.group("zebra-gone"))): there's no such conversation")
        expectEntry(.warning, "chats-ui", "Couldn't mark \(token(.group("zebra-gone"))) read")
        expectEntry(.warning, "chats-ui", "Couldn't mute \(token(.group("zebra-gone"))): there's no such conversation")
        expectEntry(.warning, "chats-ui", "Didn't pin \(token(herd.id)): it's archived")
        expectEntry(.warning, "chats-ui", "Didn't make a folder: its name is empty")
        expectEntry(.warning, "chats-ui", "Couldn't remove folder")
        expectNothingPersonal()
    }

    @Test func foldersAreLoggedWithoutTheirNames() async throws {
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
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
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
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
        expectEntry(.notice, "chats-ui", "Asked to show a folder that isn't there")
        expectEntry(.notice, "chats-ui", "Opened \(token(chat.id))")
        expectEntry(.debug, "chats-ui", "Took off the unread mark of \(token(chat.id)), as it opened")
        expectEntry(.debug, "chats-ui", "Closed the open conversation")
        expectEntry(.debug, "chats-ui", "The presence shown for \(token(chat.id)) changed")
        expectEntry(.debug, "chats-ui", "Set the draft shown for \(token(chat.id))")
        expectEntry(.debug, "chats-ui", "Cleared the draft shown for \(token(chat.id))")
        expectNothingPersonal()
    }

    @Test func customFilterLogsNoIDOrTitle() async throws {
        let scene = try await started()
        let inbox = scene.inbox
        let zebras = InboxFilter.custom(id: "zebra-filter", title: Text(verbatim: "Zebras"), matches: { _ in true })
        inbox.customFilters = [zebras]
        inbox.filter = zebras
        inbox.customFilters = []
        inbox.filter = zebras

        expectEntry(.debug, "chats-ui", "The app set 1 filters of its own")
        expectEntry(.notice, "chats-ui", "Showing the custom filter")
        expectEntry(.notice, "chats-ui", "The filter shown, one of the app's own, is gone: showing all")
        expectEntry(.notice, "chats-ui", "Asked to show a filter of the app's own that isn't set: showing all")
        expectNothingPersonal()
    }

    @Test func searchesAreLoggedWithoutWhatWasTyped() async throws {
        let scene = try await started()
        let inbox = scene.inbox
        inbox.searchText = "zebr"
        inbox.searchText = "zebra"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        #expect(await eventually { !inbox.isSearchingMessages })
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
        let scene = try await started(files: files)
        let inbox = scene.inbox
        let chat = scene.first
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
        try malformed.save(Data([1]) + Data("zebra".utf8), to: "inbox")
        let newer = InMemoryFileStore()
        try newer.save(Data([9]) + Data("{}".utf8), to: "inbox")
        let empty = InMemoryFileStore()

        let unread = PreferenceStore(files: empty, path: "inbox", log: world.log)
        #expect(await !unread.save(InboxPreferences(), revision: 1))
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
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
        try await inbox.pin(chat.id)
        var registry = Registry()
        inbox.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let failing = FaultInjectingFileStore()
        failing.fail([.remove], with: CoreError.permissionDenied)
        await #expect(throws: CoreError.permissionDenied) {
            try await PreferenceStore(files: failing, path: "inbox", log: world.log).removeAll()
        }

        expectEntry(.info, "chats-ui", "Forgot the inbox's preferences, and the drafts, presences and search it held")
        expectEntry(.info, "chats-ui.preferences", "Removed the inbox's preferences")
        expectEntry(.error, "chats-ui.preferences", "Couldn't remove the inbox's preferences")
        expectNothingPersonal()
    }
}
