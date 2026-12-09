import Foundation
import NamusKitChatsUI
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting
import Testing

/// What a row's actions do: pins, mutes, the archive, read and unread, and removing.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelActionTests {
    let world: World

    init() throws {
        world = try World()
    }

    /// Conversations with Ana, Ben, Cleo and Dev, Ana's the most recently active, and an inbox started on them.
    func started(policy: InboxPolicy = InboxPolicy()) async throws -> (InboxModel, [Conversation]) {
        var chats: [Conversation] = []
        for (offset, person) in [Cast.dev, Cast.cleo, Cast.ben, Cast.ana].enumerated() {
            let chat = try await world.direct(with: person)
            try await world.receive("Hello", in: chat, from: person, at: TimeInterval(offset))
            chats.insert(chat, at: 0)
        }
        let inbox = world.inbox(policy: policy)
        await inbox.start()
        return (inbox, chats)
    }

    // MARK: Pins

    @Test func pinnedConversationsStayAtTheTopTheLatestPinnedFirst() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[3].id)
        try await inbox.pin(chats[2].id)
        #expect(inbox.rows.map(\.id) == [chats[2].id, chats[3].id, chats[0].id, chats[1].id])
        #expect(inbox.rows.prefix(2).allSatisfy { $0.summary.isPinned })

        try await world.receive("Newer", in: chats[1], from: Cast.ben, at: 100)
        await waitUntil { inbox.rows[2].id == chats[1].id }
        #expect(inbox.rows.prefix(2).map(\.id) == [chats[2].id, chats[3].id])

        await inbox.unpin(chats[2].id)
        await inbox.unpin(chats[2].id)
        #expect(inbox.rows.first?.id == chats[3].id)
    }

    @Test func pinningPastTheLimitIsRefused() async throws {
        let (inbox, chats) = try await started(policy: InboxPolicy(maximumPinnedCount: 2))
        try await inbox.pin(chats[0].id)
        try await inbox.pin(chats[1].id)
        try await inbox.pin(chats[1].id)
        await #expect(throws: InboxError.pinLimitReached) {
            try await inbox.pin(chats[2].id)
        }
        #expect(!inbox.rows.contains { $0.id == chats[2].id && $0.summary.isPinned })
    }

    @Test func aPinTheMainListDoesntShowLeavesRoomForAnother() async throws {
        let (inbox, chats) = try await started(policy: InboxPolicy(maximumPinnedCount: 1))
        try await inbox.pin(chats[0].id)
        try await world.contacts.block(Cast.ana.fingerprint)
        await waitUntil { !inbox.rows.contains { $0.id == chats[0].id } }
        try await inbox.pin(chats[1].id)
        #expect(inbox.rows.first?.id == chats[1].id)
    }

    @Test func pinningAConversationThatIsntThereIsRefused() async throws {
        let (inbox, _) = try await started()
        await #expect(throws: InboxError.conversationNotFound) {
            try await inbox.pin(.group("nowhere"))
        }
    }

    @Test func pinsUnreadMarksAndFoldersOutliveTheModel() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[2].id)
        try await inbox.markRead(chats[1].id)
        try await inbox.markUnread(chats[1].id)
        let folder = try await inbox.createFolder(named: "Family", with: [chats[3].id])
        inbox.stop()

        let next = world.inbox()
        await next.start()
        #expect(next.rows.first?.id == chats[2].id)
        #expect(next.rows.first { $0.id == chats[1].id }?.summary.isMarkedUnread == true)
        #expect(next.folders == [folder])
    }

    // MARK: Mutes

    @Test func aMuteIsKeptInTheStore() async throws {
        let (inbox, chats) = try await started()
        try await inbox.mute(chats[0].id)
        #expect(inbox.rows[0].summary.isMuted)
        #expect(try await world.store.loadConversation(chats[0].id)?.isMuted == true)

        try await inbox.unmute(chats[0].id)
        #expect(!inbox.rows[0].summary.isMuted)
        #expect(try await world.store.loadConversation(chats[0].id)?.isMuted == false)
    }

    @Test func aMuteMadeElsewhereShowsAndOutlivesTheModel() async throws {
        let (inbox, chats) = try await started()
        var muted = try #require(try await world.store.loadConversation(chats[1].id))
        muted.isMuted = true
        try await world.store.save(muted)
        await waitUntil { inbox.rows.first { $0.id == chats[1].id }?.summary.isMuted == true }
        inbox.stop()

        let next = world.inbox()
        await next.start()
        #expect(next.rows.first { $0.id == chats[1].id }?.summary.isMuted == true)
    }

    // MARK: Archive

    @Test func archivingMovesAConversationToTheArchiveAndTakesItsPin() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[1].id)
        try await inbox.archive(chats[1].id)
        #expect(!inbox.rows.contains { $0.id == chats[1].id })
        #expect(inbox.rows(matching: .archived).map(\.id) == [chats[1].id])
        #expect(try await world.store.loadConversation(chats[1].id)?.isArchived == true)

        try await world.receive("Still archived", in: chats[1], from: Cast.ben, at: 200)
        await waitUntil { inbox.rows(matching: .archived).first?.summary.unreadCount == 2 }
        #expect(!inbox.rows.contains { $0.id == chats[1].id })

        try await inbox.unarchive(chats[1].id)
        #expect(inbox.rows.first?.id == chats[1].id)
        #expect(inbox.rows.first?.summary.isPinned == false)
    }

    @Test func archivingElsewhereTakesThePinOffToo() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[1].id)
        var archived = try #require(try await world.store.loadConversation(chats[1].id))
        archived.isArchived = true
        try await world.store.save(archived)
        await waitUntil { !inbox.rows.contains { $0.id == chats[1].id } }

        try await inbox.unarchive(chats[1].id)
        #expect(inbox.rows.first { $0.id == chats[1].id }?.summary.isPinned == false)
        #expect(try PreferenceFile.pins(in: world.files) == [])
    }

    @Test func anArchivedConversationIsntPinned() async throws {
        let (inbox, chats) = try await started()
        try await inbox.archive(chats[1].id)
        try await inbox.pin(chats[1].id)
        try await inbox.unarchive(chats[1].id)
        #expect(inbox.rows.first { $0.id == chats[1].id }?.summary.isPinned == false)
    }

    @Test func pinsPastTheLimitOnceSomeoneIsUnblockedComeOffTheEarliestFirst() async throws {
        let (inbox, chats) = try await started(policy: InboxPolicy(maximumPinnedCount: 2))
        try await inbox.pin(chats[0].id)
        try await world.contacts.block(Cast.ana.fingerprint)
        await waitUntil { !inbox.rows.contains { $0.id == chats[0].id } }
        try await inbox.pin(chats[1].id)
        try await inbox.pin(chats[2].id)

        try await world.contacts.unblock(Cast.ana.fingerprint)
        await waitUntil { inbox.rows.contains { $0.id == chats[0].id } }
        #expect(inbox.rows.filter(\.summary.isPinned).map(\.id) == [chats[2].id, chats[1].id])
        #expect(try PreferenceFile.pins(in: world.files) == [chats[2].id, chats[1].id])
    }

    // MARK: Read and unread

    @Test func markingReadReadsEveryMessageInTheStore() async throws {
        let (inbox, chats) = try await started()
        try await world.receive("Again", in: chats[0], from: Cast.ana, at: 50)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 2 }

        try await inbox.markRead(chats[0].id)
        #expect(inbox.rows[0].summary.unreadCount == 0)
        #expect(try await world.store.unreadCount(in: chats[0].id) == 0)
        #expect(inbox.badgeCount == 3)
    }

    @Test func markingUnreadShowsUntilMarkedRead() async throws {
        let (inbox, chats) = try await started()
        try await inbox.markRead(chats[0].id)
        try await inbox.markUnread(chats[0].id)
        try await inbox.markUnread(chats[0].id)
        #expect(inbox.rows[0].isUnread)
        #expect(inbox.rows[0].summary.unreadCount == 0)
        inbox.filter = .unread
        #expect(inbox.rows.contains { $0.id == chats[0].id })

        try await inbox.markRead(chats[0].id)
        #expect(!inbox.rows.contains { $0.id == chats[0].id })
    }

    @Test func markingReadThroughTheMessengerSendsReadReceiptsAsItsPolicyAllows() async throws {
        for sendsReadReceipts in [true, false] {
            let world = try World()
            let outbox = Outbox(transports: [], store: InMemoryFileStore())
            let messenger = Messenger(
                identity: Cast.user,
                store: world.store,
                outbox: outbox,
                receiptPolicy: ReceiptPolicy(sendsReadReceipts: sendsReadReceipts),
                log: world.log
            )
            let chat = try await world.direct(with: Cast.ana)
            try await world.receive("Hello", in: chat, from: Cast.ana, at: 1)
            let inbox = world.inbox(messenger: messenger)
            await inbox.start()

            try await inbox.markRead(chat.id)
            #expect(try await world.store.unreadCount(in: chat.id) == 0)
            let receipts = world.sink.entries.filter {
                $0.category == "messaging" && $0.message.hasPrefix("Sent a read receipt for 1 messages")
            }
            #expect(receipts.count == (sendsReadReceipts ? 1 : 0))
        }
    }

    @Test func markingAllReadReadsTheMainListButNotTheArchive() async throws {
        let (inbox, chats) = try await started()
        try await inbox.archive(chats[3].id)
        try await inbox.markAllRead()
        #expect(inbox.rows.allSatisfy { !$0.isUnread })
        #expect(inbox.rows(matching: .archived).first?.isUnread == true)
        #expect(inbox.badgeCount == 0)
    }

    @Test func markingAConversationThatIsntThereIsRefused() async throws {
        let (inbox, _) = try await started()
        await #expect(throws: InboxError.conversationNotFound) {
            try await inbox.markRead(.group("nowhere"))
        }
        await #expect(throws: InboxError.conversationNotFound) {
            try await inbox.markUnread(.group("nowhere"))
        }
    }

    // MARK: Removing

    @Test func removingAConversationForgetsEverythingAboutIt() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[1].id)
        try await inbox.markUnread(chats[1].id)
        let folder = try await inbox.createFolder(named: "Family", with: [chats[1].id, chats[2].id])
        inbox.selection = chats[1].id

        try await inbox.removeConversation(chats[1].id)
        #expect(!inbox.rows.contains { $0.id == chats[1].id })
        #expect(inbox.selection == nil)
        #expect(inbox.folders.first { $0.id == folder.id }?.conversations == [chats[2].id])
        #expect(try await world.store.loadConversation(chats[1].id) == nil)

        await #expect(throws: InboxError.conversationNotFound) {
            try await inbox.mute(chats[1].id)
        }
    }

    @Test func removingThroughTheMessengerTakesUndeliveredMessagesOutOfTheOutbox() async throws {
        let outbox = Outbox(transports: [], store: InMemoryFileStore())
        let messenger = Messenger(identity: Cast.user, store: world.store, outbox: outbox)
        let chat = try await world.direct(with: Cast.ana)
        let sent = try await messenger.send(Message.Body(text: "Waiting"), in: chat.id)
        let destination = Cast.ana.fingerprint.hexEncodedString()
        #expect(await outbox.state(of: sent.id.rawValue, to: destination) == .queued)

        let inbox = world.inbox(messenger: messenger)
        await inbox.start()
        try await inbox.removeConversation(chat.id)
        #expect(await outbox.state(of: sent.id.rawValue, to: destination) == nil)
        #expect(inbox.rows.isEmpty)
    }

    @Test func aConversationRemovedElsewhereLosesItsPinToo() async throws {
        let (inbox, chats) = try await started()
        try await inbox.pin(chats[2].id)
        try await world.store.removeConversation(chats[2].id)
        await waitUntil { !inbox.rows.contains { $0.id == chats[2].id } }
        try await world.direct(with: Cast.cleo)
        await waitUntil { inbox.rows.contains { $0.id == chats[2].id } }
        #expect(inbox.rows.first { $0.id == chats[2].id }?.summary.isPinned == false)
    }
}
