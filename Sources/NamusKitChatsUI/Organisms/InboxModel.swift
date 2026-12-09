import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitMessaging
import NamusKitSearch
import NamusKitUI
import Observation
import SwiftUI

/// The model behind an inbox screen: the person's conversations as rows, kept up to date from the message store,
/// their contacts and their groups, with filters, search, and the actions a row offers.
///
/// - **Live.** ``start()`` lists the conversations and follows the stores from then on: a message that arrives, a
///   contact renamed or a group renamed changes the rows it touches. Each row is an ``InboxRow`` with the
///   ``NamusKitUI/ThreadSummary`` NamusKitUI's inbox views show.
/// - **Filters.** ``filter`` picks what ``rows`` holds: the main list, its unread conversations, groups, contacts,
///   one of the person's ``folders``, the archive or the requests (see ``InboxFilter``).
/// - **Search.** Set ``searchText`` and ``searchResults`` fills with the conversations whose names match at once, and
///   with the messages whose words match once the person stops typing, from a search index a ``MessageIndexer``
///   feeds.
/// - **Actions.** Pin, mute, archive, mark read or unread, remove, and folders. Muting, archiving and reading change
///   the conversation in the message store, so other screens see them too; pins, unread marks and folders are kept by
///   the model in a file of their own.
///
/// ```swift
/// struct InboxScreen: View {
///     @State private var inbox: InboxModel
///
///     init(store: MessageStore, messenger: Messenger, files: any FileStore, log: Log) {
///         _inbox = State(initialValue: InboxModel(store: store, messenger: messenger, files: files, log: log))
///     }
///
///     var body: some View {
///         List(inbox.rows, selection: $inbox.selection) { row in
///             ListRow(row.summary.title)
///         }
///         .searchable(text: $inbox.searchText)
///         .task { await inbox.start() }
///     }
/// }
/// ```
///
/// A group's conversation is matched with its group through `groupID`: by default, the conversation of a group is
/// `Conversation(group: state.id.description, …)`.
///
/// Tell the model what only the app knows: who is around or composing with ``setPresence(_:for:)``, words left in a
/// conversation's composer with ``setDraft(_:for:)``, and which conversation is open through ``selection``, which
/// takes off the person's unread mark.
///
/// The model logs what it does under "chats-ui", searches under "chats-ui.search" and its file under
/// "chats-ui.preferences": conversations only redacted, and never a name, a message's words, a draft, a folder's name
/// or what was searched for.
@MainActor
@Observable
public final class InboxModel {
    // MARK: What the screen shows

    /// The conversations ``filter`` shows, in order: the pinned ones first, the latest pinned at the top, then the
    /// rest, the most recently active first.
    public internal(set) var rows: [InboxRow] = []

    /// Which conversations ``rows`` holds; ``InboxFilter/all`` at first.
    ///
    /// It never shows a folder that isn't there: set to one, or showing one that's removed, it gives way to
    /// ``InboxFilter/all``.
    public var filter: InboxFilter = .all {
        didSet { filterChanged(from: oldValue) }
    }

    /// The person's folders, in the order they made them.
    public internal(set) var folders: [InboxFolder] = []

    /// How many conversations an app's tab or icon counts: those of the main list that are unread or marked unread
    /// and aren't muted, and any muted or archived group with an unread reply to one of the person's messages.
    public internal(set) var badgeCount = 0

    /// The conversation open now, for a list's selection and for opening one from elsewhere, such as a notification;
    /// nil while none is.
    ///
    /// Opening a conversation takes off the person's unread mark. Reading its messages is the conversation screen's.
    public var selection: Conversation.ID? {
        didSet { selectionChanged(from: oldValue) }
    }

    /// What the person typed in the search field; empty while they aren't searching.
    public var searchText = "" {
        didSet { searchTextChanged(from: oldValue) }
    }

    /// What the search found for ``searchText``.
    public internal(set) var searchResults = InboxSearchResults()

    /// Whether the search for messages is under way, waiting for the person to stop typing or for the index.
    public internal(set) var isSearchingMessages = false

    /// Whether the first list is in, from ``start()``: until then the rows are empty because they aren't read yet.
    public internal(set) var hasLoaded = false

    /// The choices the app made about its inbox.
    public let policy: InboxPolicy

    /// Every row, whatever the filter, in order.
    var allRows: [InboxRow] = []

    // MARK: Dependencies

    let service: any InboxService
    let contacts: ContactStore?
    let groups: GroupStore?
    let search: (any MessageSearch)?
    let preferenceStore: PreferenceStore
    let path: String
    let stopwatch: Stopwatch
    let making: InboxContent.Making
    let log: Log
    let searchLog: Log

    // MARK: Inputs and work under way

    /// What the rows are made from.
    @ObservationIgnored var content = InboxContent()
    /// Which group conversations have an unread reply to the person.
    @ObservationIgnored var replies = ReplyTracker()
    /// Whether the message store's list was read, so preferences can be matched with the conversations that exist.
    @ObservationIgnored var hasSummaries = false
    /// Whether the preferences file was read, or a data wipe emptied it.
    @ObservationIgnored var preferencesAreLoaded = false
    /// The read of the preferences file under way, which every caller that needs it joins.
    @ObservationIgnored var preferencesLoad: Task<Void, Never>?
    /// Counts data wipes, so a read of the file that began before one is dropped.
    @ObservationIgnored var preferencesGeneration = 0
    /// Changes made to the preferences before the file was read, to make again on what it holds.
    @ObservationIgnored var unloadedChanges: [(inout InboxPreferences) -> Void] = []
    /// The revision of the preferences last handed to the file.
    @ObservationIgnored var preferenceRevision = 0
    /// Whether the preferences changed since they were last saved.
    @ObservationIgnored var needsSave = false
    @ObservationIgnored var isStarted = false
    /// Counts starts and stops, so work a start began stops once the model stops, or starts again.
    @ObservationIgnored var runID = 0
    @ObservationIgnored var isFollowingContacts = false
    @ObservationIgnored var isFollowingGroups = false
    @ObservationIgnored var followTasks: [Task<Void, Never>] = []
    @ObservationIgnored var searchTask: Task<Void, Never>?
    /// How many group conversations matched no group when the rows were last made.
    @ObservationIgnored var unmatchedGroupCount = 0

    /// Creates a model. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - store: Where the conversations and their messages are kept.
    ///   - messenger: The messenger that sends from the store, if the app has one. Through it, marking a conversation
    ///     read sends read receipts as its `ReceiptPolicy` allows, and removing a conversation also takes its
    ///     undelivered messages out of the outbox. Without one, the store marks and removes, no receipt goes for
    ///     messages marked read here, ever, and messages waiting in the outbox still go.
    ///   - contacts: The person's contacts, for people's names, the contacts filter and who is blocked; none by
    ///     default, when rows name people by their fingerprints.
    ///   - groups: The person's groups, for their names; none by default, when rows name a group by its
    ///     conversation's title or its members.
    ///   - index: The search index a ``MessageIndexer`` keeps, for searching messages; none by default, when search
    ///     finds conversations only.
    ///   - files: Where the person's pins, unread marks and folders are kept, such as a `DiskFileStore` with data
    ///     protection: they name conversations.
    ///   - path: The file they're kept in, within `files`; `"inbox"` by default.
    ///   - policy: The pin limit, whether blocked people show, and how search behaves.
    ///   - clock: The clock that waits for the person to stop typing. Tests pass one they move by hand.
    ///   - preview: How a row shows a message; ``MessagePreview/init(_:)`` by default. Called for each row's last
    ///     message whenever the rows are made, so keep it quick.
    ///   - image: The picture of a conversation, for the app's image loader; none by default, when rows show initials.
    ///   - groupID: The group whose name a group's conversation shows; by default, the group whose identifier's text
    ///     is the conversation's key, as for `Conversation(group: state.id.description, …)`.
    ///   - log: Where the model writes what it does; nothing by default.
    public convenience init(
        store: MessageStore,
        messenger: Messenger? = nil,
        contacts: ContactStore? = nil,
        groups: GroupStore? = nil,
        index: SearchIndex? = nil,
        files: any FileStore,
        path: String = "inbox",
        policy: InboxPolicy = InboxPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        preview: @escaping @Sendable (Message) -> MessagePreview = MessagePreview.init,
        image: @escaping @Sendable (Conversation.ID) -> ImageReference? = { _ in nil },
        groupID: @escaping @Sendable (Conversation.ID) -> GroupID? = { id in
            guard case .group(let key) = id else { return nil }
            return try? GroupID(hexEncoded: key)
        },
        log: Log = .disabled
    ) {
        self.init(
            service: MessagingInboxService(store: store, messenger: messenger),
            contacts: contacts,
            groups: groups,
            search: index.map { IndexMessageSearch(index: $0) },
            files: files,
            path: path,
            policy: policy,
            clock: clock,
            making: InboxContent.Making(preview: preview, image: image, groupID: groupID),
            log: log
        )
    }

    /// Creates a model on a service of its own, as tests do to make it fail or wait on command.
    init(
        service: any InboxService,
        contacts: ContactStore? = nil,
        groups: GroupStore? = nil,
        search: (any MessageSearch)? = nil,
        files: any FileStore,
        path: String = "inbox",
        policy: InboxPolicy = InboxPolicy(),
        clock: some Clock<Duration>,
        making: InboxContent.Making,
        log: Log
    ) {
        self.service = service
        self.contacts = contacts
        self.groups = groups
        self.search = search
        self.path = path
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.making = making
        var log = log
        log.category = "chats-ui"
        self.log = log
        var searchLog = log
        searchLog.category = "chats-ui.search"
        self.searchLog = searchLog
        preferenceStore = PreferenceStore(files: files, path: path, log: log)
    }

    isolated deinit {
        for task in followTasks {
            task.cancel()
        }
        searchTask?.cancel()
    }

    // MARK: Running

    /// Lists the conversations, then follows the stores until ``stop()``, or until the model goes. Returns once the
    /// first list is in (see ``hasLoaded``). Calling it again while it runs does nothing, and a start that a stop
    /// overtakes follows nothing.
    ///
    /// Call it as the screen appears, from SwiftUI's `task`; it returns quickly, so the screen's task ends while the
    /// model keeps following.
    public func start() async {
        guard !isStarted else {
            log.debug("Following the stores already: the start does nothing")
            return
        }
        isStarted = true
        runID &+= 1
        let run = runID
        log.info("Started the inbox")
        await loadPreferencesIfNeeded()
        guard runID == run else {
            log.debug("Stopped while starting: following nothing")
            return
        }
        await loadFirstLists()
        guard runID == run else {
            log.debug("Stopped while starting: following nothing")
            return
        }
        hasLoaded = true
        await followSummaries(run)
        await followContacts(run)
        await followGroups(run)
    }

    /// Stops following the stores, and stops the search. The rows stay as they are; ``start()`` follows the stores
    /// again.
    public func stop() {
        guard isStarted else {
            log.debug("Not following the stores: the stop does nothing")
            return
        }
        isStarted = false
        runID &+= 1
        isFollowingContacts = false
        isFollowingGroups = false
        for task in followTasks {
            task.cancel()
        }
        followTasks = []
        searchTask?.cancel()
        searchTask = nil
        isSearchingMessages = false
        log.info("Stopped the inbox")
    }

    /// Adds the model's step to a data wipe: it forgets the person's pins, unread marks and folders, here and in their
    /// file, and the drafts, presences and search it holds.
    public nonisolated func register(into registry: inout Registry) {
        let preferenceStore = preferenceStore
        registry.add(DataWipe.Step("chats-ui:\(path)") { [weak self] in
            let revision = await self?.forgetPreferences() ?? 0
            try await preferenceStore.removeAll(through: revision)
        })
    }

    // MARK: Filters

    /// The filters a filter bar offers: all, unread, contacts when the model has the person's contacts, and groups,
    /// then the person's folders. The archive and the requests open from rows of their own, with
    /// ``rows(matching:)``.
    public var filters: [InboxFilter] {
        let standard: [InboxFilter] = contacts == nil ? [.all, .unread, .groups] : [.all, .unread, .contacts, .groups]
        return standard + folders.map { .folder($0.id) }
    }

    /// The name a filter bar shows for `filter`: the kit's word for a standard filter, and the person's own name for
    /// a folder.
    public func title(for filter: InboxFilter) -> Text {
        if let title = Words.title(of: filter) {
            return title
        }
        guard case .folder(let id) = filter, let folder = folders.first(where: { $0.id == id }) else {
            return Text(verbatim: "")
        }
        return Text(verbatim: folder.name)
    }

    /// The conversations `filter` shows, in the inbox's order, whatever ``filter`` is now: for the archive's row and
    /// its screen, the requests', or a count on a filter's chip.
    public func rows(matching filter: InboxFilter) -> [InboxRow] {
        var folder: Set<Conversation.ID> = []
        if case .folder(let id) = filter {
            folder = Set(folders.first { $0.id == id }?.conversations ?? [])
        }
        return allRows.filter { filter.includes($0, folder: folder) }
    }

    // MARK: Changes the person makes to what's shown

    private func filterChanged(from oldValue: InboxFilter) {
        guard filter != oldValue else { return }
        if case .folder(let id) = filter, !folders.contains(where: { $0.id == id }) {
            log.notice("Asked to show a folder that isn't there, \(redacted: id): showing all")
            filter = .all
            showRows()
            return
        }
        log.notice("Showing the \(public: filter.logName) filter")
        showRows()
    }

    private func selectionChanged(from oldValue: Conversation.ID?) {
        guard selection != oldValue else { return }
        guard let selection else {
            log.debug("Closed the open conversation")
            return
        }
        log.notice("Opened \(redacted: selection)")
        guard mayHold({ $0.unreadMarks.contains(selection) }) else { return }
        log.debug("Took off the unread mark of \(redacted: selection), as it opened")
        changePreferences { $0.setUnreadMark(false, for: selection) }
        Task { await self.savePreferences() }
    }
}
