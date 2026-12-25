import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitModeration
import NamusKitNotifications
import NamusKitSearch
import NamusKitUI

/// An inbox over NamusKitMessaging, NamusKitContacts and the app's group membership: NamusKitChatsUI's `InboxModel`,
/// with the person's conversations from a `MessageStore`, their names from a `ContactStore`, whom they blocked from
/// the app's NamusKitModeration `BlockList`, their groups' members from a `GroupMembership`, and mutes in the app's
/// `MuteList`.
///
/// - **Names.** Everyone is named by NamusKitContacts' one rule: a contact by their contact's name, anyone else by the
///   start of their fingerprint, with the name they gave kept apart as theirs. A conversation about a subject is
///   named by its person, and its subject line is the app's to give. A group with no title of its own is titled by
///   its other members.
/// - **Blocks.** A person the app's block list blocks, by the `PersonID` their conversations name them by, is hidden
///   as the inbox's policy says, the moment they're blocked anywhere in the app, and shows again once unblocked.
/// - **Mutes.** A conversation is muted under its record's identifier, and a person under their `PersonID`, which
///   covers every conversation with them, those about a subject included, and never a group's: the same mutes the
///   app's notifications and a person's profile use.
/// - **Following.** ``run()`` names the rows, starts the model and keeps the names in step with the contacts, the
///   block list and the groups while it runs. Run it from the inbox screen's task: each time the screen shows, the
///   list is read again with the mutes as they are then, so one made on a person's profile shows.
///
/// ```swift
/// let inbox = MessengerInbox(
///     messenger: messenger, store: messages, contacts: contacts, groups: membership,
///     you: identity.fingerprint, mutes: mutes, blocks: blocks, search: index, files: files, log: log
/// )
///
/// InboxScreen(model: inbox.model)
///     .task { await inbox.run() }
/// ```
///
/// It logs under "chat-messaging.inbox", people and groups only redacted; the model logs under "chats-ui".
@MainActor
public final class MessengerInbox {
    /// The model the inbox screen shows.
    public let model: InboxModel

    private let service: MessagingInboxService
    private let store: MessageStore
    private let contacts: ContactStore
    private let blocks: BlockList
    private let groups: (any GroupMembership)?
    private let you: Fingerprint
    private let marks: ContactsInboxDirectory.Marks
    private let log: Log
    /// The person's contacts and requests, as last read.
    private var snapshot = ContactStore.Snapshot()
    /// The app's block list, as last read.
    private var blockSnapshot: BlockList.Snapshot
    /// Each group's other members, by its conversation, as last read.
    private var groupMembers: [ConversationRecord.ID: [PersonID]] = [:]

    /// Creates an inbox. It reads nothing until ``run()``.
    ///
    /// - Parameters:
    ///   - messenger: The messenger that marks read, sending receipts, and removes conversations, whose offer kind
    ///     the inbox reads offers in.
    ///   - store: The store the messenger was made with.
    ///   - contacts: The person's contacts, which name people and fill the contacts filter.
    ///   - groups: Who is in each group, the membership the messenger was made with; nil, the default, when the app
    ///     has no groups, and a group is titled by its conversation's title.
    ///   - you: The fingerprint of the person using the app, left out of the members a group is titled by.
    ///   - mutes: The app's mutes, the ones its notifications follow.
    ///   - blocks: The app's block list, which says who is blocked: the one its other screens block in, so a block
    ///     made anywhere hides the person's conversations at once.
    ///   - search: The index a ``MessageIndexer`` keeps, where messages are found by their words; nil, the default,
    ///     when search finds conversations by their names only.
    ///   - files: Where the person's pins, unread marks and folders are kept, such as a `DiskFileStore` with data
    ///     protection: they name conversations.
    ///   - path: The file they're kept in, within `files`; `"inbox"` by default.
    ///   - policy: The filters offered, the pin limit, whether blocked people show, and how search behaves.
    ///   - verifications: What the app checked about a contact, shown after their name; nothing by default.
    ///   - highlight: One status the app shows after a person's name and its checks; none by default.
    ///   - subject: What a subject is, as the row of a conversation about it shows it; no subject line by default.
    ///   - clock: The clock that waits for the person to stop typing, and for a timed mute to end.
    ///   - now: The date by the app's clock, which says whether a mute has ended: the one `mutes` reads.
    ///   - preview: How a row shows a message; `MessagePreview.init(_:)` by default.
    ///   - log: Where the inbox writes what it does; nothing by default.
    public init(
        messenger: Messenger,
        store: MessageStore,
        contacts: ContactStore,
        groups: (any GroupMembership)? = nil,
        you: Fingerprint,
        mutes: MuteList,
        blocks: BlockList,
        search: SearchIndex? = nil,
        files: any FileStore,
        path: String = "inbox",
        policy: InboxPolicy = InboxPolicy(),
        verifications: @escaping @Sendable (Contact) -> [VerificationKind] = { _ in [] },
        highlight: @escaping @Sendable (PersonID) -> Highlight? = { _ in nil },
        subject: @escaping @Sendable (ConversationRecord.Subject, ConversationRecord.ID) -> ThreadSummary.Subject? =
            { _, _ in nil },
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        preview: @escaping @Sendable (MessageRecord) -> MessagePreview = MessagePreview.init,
        log: Log = .disabled
    ) {
        service = MessagingInboxService(store: store, messenger: messenger, mutes: mutes)
        marks = ContactsInboxDirectory.Marks(verifications: verifications, highlight: highlight, subject: subject)
        blockSnapshot = blocks.snapshot
        model = InboxModel(
            service: service,
            directory: ContactsInboxDirectory(blocks: blockSnapshot, marks: marks),
            search: search.map { IndexMessageSearch(index: $0) },
            files: files,
            path: path,
            policy: policy,
            clock: clock,
            now: now,
            preview: preview,
            log: log
        )
        self.store = store
        self.contacts = contacts
        self.blocks = blocks
        self.groups = groups
        self.you = you
        var log = log
        log.category = "chat-messaging.inbox"
        self.log = log
    }

    /// Names the rows from the contacts, the block list and the groups, lists the conversations again with the mutes
    /// as they are now, starts the model if it isn't running, and keeps the names in step with the contacts, the block
    /// list and the groups until the task that called it is cancelled: every change to the contacts, the blocks, the
    /// groups' members or the group conversations made once it starts reaches the rows. The model keeps following the
    /// conversations after that, as its `start()` says.
    public func run() async {
        // The streams open before the first read, so a change made once the rows show is never missed.
        let contactUpdates = await contactUpdates()
        let blockUpdates = blocks.updates()
        let groupUpdates = await groupUpdates()
        let conversationUpdates = groups == nil ? nil : await store.updates()
        await readContacts()
        blockSnapshot = blocks.snapshot
        await readGroups(in: groupConversations())
        directoryChanged()
        service.reportAgain()
        await model.start()
        await withDiscardingTaskGroup { group in
            if let contactUpdates {
                group.addTask { await self.followContacts(contactUpdates) }
            }
            group.addTask { await self.followBlocks(blockUpdates) }
            if let groupUpdates {
                group.addTask { await self.followGroups(groupUpdates) }
            }
            if let conversationUpdates {
                group.addTask { await self.followNewGroups(conversationUpdates) }
            }
        }
        log.debug("Stopped following the contacts, the blocks and the groups")
    }

    // MARK: Following

    /// The contacts' changes from now on; nil when they can't be followed.
    private func contactUpdates() async -> AsyncStream<ContactStore.Snapshot>? {
        do {
            return try await contacts.updates()
        } catch {
            log.error("Couldn't follow the contacts: \(error)")
            return nil
        }
    }

    /// The groups whose members change from now on; nil when the app has no groups, or they can't be followed.
    private func groupUpdates() async -> AsyncStream<Set<String>>? {
        guard let groups else { return nil }
        do {
            return try await groups.updates()
        } catch {
            log.error("Couldn't follow the groups' members: \(error)")
            return nil
        }
    }

    /// Follows the contacts until the task is cancelled, naming the rows again as they change.
    private func followContacts(_ updates: AsyncStream<ContactStore.Snapshot>) async {
        for await snapshot in updates {
            self.snapshot = snapshot
            directoryChanged()
        }
    }

    /// Follows the app's block list until the task is cancelled, hiding or showing a person's rows as they're blocked
    /// or unblocked.
    private func followBlocks(_ updates: AsyncStream<BlockList.Snapshot>) async {
        for await changed in updates where changed != blockSnapshot {
            blockSnapshot = changed
            directoryChanged()
        }
    }

    /// Follows the groups' members until the task is cancelled, titling their rows again as they change.
    private func followGroups(_ updates: AsyncStream<Set<String>>) async {
        for await changed in updates {
            await readGroups(in: changed.map { ConversationRecord.ID(Conversation.ID.group($0)) })
            directoryChanged()
        }
    }

    /// Follows the store until the task is cancelled, reading the members of each group whose conversation it adds.
    private func followNewGroups(_ updates: AsyncStream<MessageStore.Change>) async {
        for await change in updates {
            guard case .conversationSaved(let conversation) = change, conversation.kind == .group else { continue }
            let id = ConversationRecord.ID(conversation.id)
            guard groupMembers[id] == nil else { continue }
            await readGroups(in: [id])
            directoryChanged()
        }
    }

    // MARK: Reading

    /// Reads the contacts; keeps those read before when they can't be read.
    private func readContacts() async {
        do {
            snapshot = try await contacts.snapshot()
        } catch {
            log.error("Couldn't read the contacts: \(error)")
        }
    }

    /// The group conversations the store holds now.
    private func groupConversations() async -> [ConversationRecord.ID] {
        guard groups != nil else { return [] }
        do {
            return try await store.loadSummaries(includingArchived: true)
                .filter { $0.conversation.kind == .group }
                .map { ConversationRecord.ID($0.id) }
        } catch {
            log.error("Couldn't list the group conversations: \(error)")
            return []
        }
    }

    /// Reads the members of the groups `ids` name, the person using the app left out; forgets a group no longer
    /// held, and keeps the members read before of one that can't be read.
    private func readGroups(in ids: [ConversationRecord.ID]) async {
        guard let groups else { return }
        for id in ids {
            guard case .group(let group)? = Conversation.ID(id) else { continue }
            do {
                groupMembers[id] = try await groups.members(of: group)?
                    .map(\.fingerprint)
                    .filter { $0 != you }
                    .map(PersonID.init)
            } catch {
                log.error("Couldn't read the members of group \(redacted: id): \(error)")
            }
        }
    }

    /// Gives the model a directory of the people, the blocks and the groups as last read.
    private func directoryChanged() {
        let directory = ContactsInboxDirectory(snapshot, blocks: blockSnapshot, groups: groupMembers, marks: marks)
        model.directory = directory
        log.debug("""
            Named the rows by \(snapshot.contacts.count) contacts, \(directory.blockedCount) blocked, and \
            \(groupMembers.count) groups' members
            """)
    }
}
