import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI
import Observation
import SwiftUI

/// The model behind an inbox screen: the person's conversations as rows, kept up to date from the app's service and
/// named through its directory, with filters, search, and the actions a row offers.
///
/// - **Live.** ``start()`` lists the conversations and follows the service from then on: a message that arrives
///   changes the rows it touches, and so does a new ``directory`` the app sets when a name, a picture or a block
///   changes. Each row is an ``InboxRow`` with the ``NamusKitUI/ThreadSummary`` NamusKitUI's inbox views show.
/// - **Filters.** ``filter`` picks what ``rows`` holds: the main list, its unread conversations, groups, contacts,
///   one of the app's ``customFilters``, one of the person's ``folders``, the archive or the requests (see
///   ``InboxFilter``).
/// - **Search.** Set ``searchText`` and ``searchResults`` fills with the conversations whose names match at once, and
///   with the messages whose words match once the person stops typing, from the app's ``MessageSearch``.
/// - **Actions.** Pin, mute, archive, mark read or unread, remove, and folders. Muting, archiving and reading go
///   through the service, so other screens see them too; pins, unread marks and folders are kept by the model in a
///   file of their own. A conversation is muted for a while or until it's unmuted, and so is a person, with every
///   conversation with them; a muted row offers Unmute, and shows unmuted once a timed mute ends.
///
/// It speaks in the app's own identifiers: NamusKitChatUI's `ConversationRecord` and `MessageRecord`, the same records
/// the conversation screens read, and NamusKitCore's `PersonID`.
///
/// ```swift
/// struct InboxScreen: View {
///     @State private var inbox: InboxModel
///
///     init(service: some InboxService, directory: some InboxDirectory, files: any FileStore, log: Log) {
///         _inbox = State(initialValue: InboxModel(service: service, directory: directory, files: files, log: log))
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
/// Tell the model what only the app knows: who is around or composing with ``setPresence(_:for:)``, words left in a
/// conversation's composer with ``setDraft(_:for:)``, and which conversation is open through ``selection``, which
/// takes off the person's unread mark.
///
/// The model logs what it does under "chats-ui", searches under "chats-ui.search" and its file under
/// "chats-ui.preferences": conversations only redacted, and never a name, a message's words, a draft, a folder's name
/// or what was searched for, nor an app's filter's ID or title.
@MainActor
@Observable
public final class InboxModel {
    // MARK: What the screen shows

    /// The conversations ``filter`` shows, in order: the pinned ones first, the latest pinned at the top, then the
    /// rest, the most recently active first.
    public internal(set) var rows: [InboxRow] = []

    /// Which conversations ``rows`` holds; ``InboxFilter/all`` at first.
    ///
    /// It never shows a folder that isn't there, or an app's filter that isn't among ``customFilters``: set to one, or
    /// showing one that goes, it gives way to ``InboxFilter/all``.
    public var filter: InboxFilter = .all {
        didSet { filterChanged(from: oldValue) }
    }

    /// The app's own filters: on the filter bar after the kit's and before the person's folders; none by default.
    ///
    /// Only ``InboxFilter/custom(id:title:matches:)`` filters count, the first of each ID. Set them again when what
    /// they match on changes: the rows are filtered again, and a filter shown that's gone gives way to
    /// ``InboxFilter/all``.
    ///
    /// ```swift
    /// inbox.customFilters = [
    ///     .custom(id: "selling", title: Text("Selling"), matches: { $0.subject.map(listings.isMine) ?? false })
    /// ]
    /// ```
    public var customFilters: [InboxFilter] {
        get { appFilters }
        set {
            appFilters = Self.appFilters(in: newValue)
            customFiltersChanged()
        }
    }

    /// The person's folders, in the order they made them.
    public internal(set) var folders: [InboxFolder] = []

    /// How many conversations an app's tab or icon counts: those of the main list that are unread or marked unread
    /// and aren't muted, by their own mute or their person's, and any muted or archived group with an unread reply to
    /// one of the person's messages. A muted conversation keeps its own count on its row.
    public internal(set) var badgeCount = 0

    /// The conversation open now, for a list's selection and for opening one from elsewhere, such as a notification;
    /// nil while none is.
    ///
    /// Opening a conversation takes off the person's unread mark. Reading its messages is the conversation screen's.
    public var selection: ConversationRecord.ID? {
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

    /// How the app names the people, groups and subjects of its conversations: a snapshot. Set a new one when a name,
    /// a picture, a contact, a block, a group or a subject changes; the rows and what a search matches are made again.
    public var directory: any InboxDirectory {
        get { content.directory }
        set {
            content.directory = newValue
            directoryChanged()
        }
    }

    /// Every row, whatever the filter, in order.
    var allRows: [InboxRow] = []
    /// The app's own filters, as ``customFilters`` keeps them.
    var appFilters: [InboxFilter] = []

    // MARK: Dependencies

    let service: any InboxService
    let search: (any MessageSearch)?
    let preferenceStore: PreferenceStore
    let path: String
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let preview: @Sendable (MessageRecord) -> MessagePreview
    let log: Log
    let searchLog: Log

    // MARK: Inputs and work under way

    /// What the rows are made from.
    @ObservationIgnored var content: InboxContent
    /// Which group conversations have an unread reply to the person.
    @ObservationIgnored var replies = ReplyTracker()
    /// Whether the service's list was read, so preferences can be matched with the conversations that exist.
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
    @ObservationIgnored var followTasks: [Task<Void, Never>] = []
    @ObservationIgnored var searchTask: Task<Void, Never>?
    /// The wait for the soonest end of a timed mute, which shows its conversation unmuted then.
    @ObservationIgnored var muteEndWait: (end: Date, task: Task<Void, Never>)?
    /// How many group conversations had no group in the directory when the rows were last made.
    @ObservationIgnored var unmatchedGroupCount = 0

    /// Creates a model. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - service: Where the conversations are listed, and what muting, archiving, reading and removing go through.
    ///   - directory: How the app names the people, groups and subjects of its conversations; set a new one on
    ///     ``directory`` when it changes.
    ///   - search: Where messages are found by their words, such as an ``IndexMessageSearch``; none by default, when
    ///     search finds conversations by their names only.
    ///   - files: Where the person's pins, unread marks and folders are kept, such as a `DiskFileStore` with data
    ///     protection: they name conversations.
    ///   - path: The file they're kept in, within `files`; `"inbox"` by default.
    ///   - policy: The filters offered, the pin limit, whether blocked people show, and how search behaves.
    ///   - clock: The clock that waits for the person to stop typing, and for a timed mute to end. Tests pass one they
    ///     move by hand.
    ///   - now: The date by the app's clock, which says whether a mute has ended. Tests pass their clock's.
    ///   - preview: How a row shows a message; ``MessagePreview/init(_:)`` by default. Called for each row's last
    ///     message whenever the rows are made, so keep it quick.
    ///   - log: Where the model writes what it does; nothing by default.
    public init(
        service: any InboxService,
        directory: any InboxDirectory,
        search: (any MessageSearch)? = nil,
        files: any FileStore,
        path: String = "inbox",
        policy: InboxPolicy = InboxPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        preview: @escaping @Sendable (MessageRecord) -> MessagePreview = MessagePreview.init,
        log: Log = .disabled
    ) {
        self.service = service
        self.search = search
        self.path = path
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        self.preview = preview
        content = InboxContent(directory: directory)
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
        muteEndWait?.task.cancel()
    }

    // MARK: Running

    /// Lists the conversations, then follows the service until ``stop()``, or until the model goes. Returns once the
    /// first list is in (see ``hasLoaded``). Calling it again while it runs does nothing, and a start that a stop
    /// overtakes follows nothing.
    ///
    /// Call it as the screen appears, from SwiftUI's `task`; it returns quickly, so the screen's task ends while the
    /// model keeps following.
    public func start() async {
        guard !isStarted else {
            log.debug("Following the service already: the start does nothing")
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
    }

    /// Stops following the service, and stops the search. The rows stay as they are; ``start()`` follows the service
    /// again.
    public func stop() {
        guard isStarted else {
            log.debug("Not following the service: the stop does nothing")
            return
        }
        isStarted = false
        runID &+= 1
        for task in followTasks {
            task.cancel()
        }
        followTasks = []
        searchTask?.cancel()
        searchTask = nil
        muteEndWait?.task.cancel()
        muteEndWait = nil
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

    /// The filters a filter bar offers: the kit's, as the policy's ``InboxPolicy/standardFilters`` give them, then
    /// the app's ``customFilters``, then the person's folders. The archive and the requests open from rows of their
    /// own, with ``rows(matching:)``.
    public var filters: [InboxFilter] {
        policy.standardFilters + appFilters + folders.map { .folder($0.id) }
    }

    /// The name a filter bar shows for `filter`: the kit's word for a standard filter, the app's title for one of its
    /// own, and the person's own name for a folder.
    public func title(for filter: InboxFilter) -> Text {
        if let title = Words.title(of: filter) {
            return title
        }
        switch filter {
        case .custom(_, let title, _):
            return title
        case .folder(let id):
            return folders.first { $0.id == id }.map { Text(verbatim: $0.name) } ?? Text(verbatim: "")
        case .all, .unread, .groups, .contacts, .archived, .requests:
            return Text(verbatim: "")
        }
    }

    /// The conversations `filter` shows, in the inbox's order, whatever ``filter`` is now: for the archive's row and
    /// its screen, the requests', or a count on a filter's chip.
    public func rows(matching filter: InboxFilter) -> [InboxRow] {
        var folder: Set<ConversationRecord.ID> = []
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
        if case .custom = filter, !appFilters.contains(filter) {
            log.notice("Asked to show a filter of the app's own that isn't set: showing all")
            filter = .all
            showRows()
            return
        }
        log.notice("Showing the \(public: filter.logName) filter")
        showRows()
    }

    private func selectionChanged(from oldValue: ConversationRecord.ID?) {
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

    /// Filters the rows again by the app's new filters. The filter shown, if it's one of theirs, takes the new rule of
    /// its ID, or gives way to all when it's gone.
    private func customFiltersChanged() {
        log.debug("The app set \(appFilters.count) filters of its own")
        if case .custom = filter {
            if let current = appFilters.first(where: { $0 == filter }) {
                filter = current
            } else {
                log.notice("The filter shown, one of the app's own, is gone: showing all")
                filter = .all
            }
        }
        showRows()
    }

    /// The filters of `filters` an app may set as its own: each ``InboxFilter/custom(id:title:matches:)`` filter, the
    /// first of each ID.
    private static func appFilters(in filters: [InboxFilter]) -> [InboxFilter] {
        var kept: [InboxFilter] = []
        for filter in filters where !kept.contains(filter) {
            if case .custom = filter {
                kept.append(filter)
            }
        }
        return kept
    }

    /// Names the rows again through the new directory. Someone blocked or unblocked changes what the main list shows,
    /// so the pins' rules apply again, and a change they make is saved.
    private func directoryChanged() {
        log.debug("The directory changed")
        reconcilePreferences()
        rebuild()
        guard needsSave else { return }
        Task { await self.savePreferences() }
    }
}
