import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitUI
import Observation

/// The model behind a contact list: the person's contacts in sections, the requests waiting either way, and the
/// people they blocked, kept up to date from their `ContactStore` and the app's `BlockList`, with search and the
/// actions each row offers.
///
/// - **Live.** ``start()`` reads the store and the block list and follows them from then on: a request that arrives,
///   a contact renamed or verified elsewhere, someone blocked on another screen, a request that expires, each shows at
///   once. Every person is a ``PersonSummary`` ready for NamusKitUI's views.
/// - **Sections.** ``sections`` follow the ``policy``: by name or newest first, grouped under initials or not. Their
///   titles make the section index of a grouped list.
/// - **Safety.** A request from someone whose name is like a contact's carries a ``SafetyNotice``: they may be that
///   contact on a new device, or someone passing for them. So does a contact whose keys the app says changed, until
///   the person verifies them.
/// - **Search.** Set ``searchText`` and every list keeps only the people whose names hold it.
/// - **Actions.** Accept, decline or block a request; take back or resend one the person sent; block, unblock or
///   remove a contact. Each acceptance or request goes to the app's ``ContactMessageDelivery`` as soon as the store
///   saves it. Blocks are made in the app's block list, the one its other screens block in too.
///
/// ```swift
/// struct ContactsScreen: View {
///     @State private var list: ContactListModel
///
///     init(store: ContactStore, blocks: BlockList, outbox: Outbox, log: Log) {
///         _list = State(initialValue: ContactListModel(contacts: store, blocks: blocks, delivery: outbox, log: log))
///     }
///
///     var body: some View {
///         List {
///             ForEach(list.sections) { section in
///                 Section(section.title) {
///                     ForEach(section.people) { person in ListRow(person.name) }
///                 }
///             }
///         }
///         .searchable(text: $list.searchText)
///         .task { await list.start() }
///         .onDisappear { list.stop() }
///     }
/// }
/// ```
///
/// Tell the model what only the app knows, who is around, with ``setPresence(_:for:)``, and call ``reloadPeople()``
/// when a picture or a contact's keys change.
///
/// The model logs under "contacts-ui.list": people only redacted, and never a name, a nickname or what was searched
/// for.
@MainActor
@Observable
public final class ContactListModel {
    // MARK: What the screen shows

    /// The contacts that ``searchText`` matches, in the ``policy``'s order and sections. Empty until ``start()``
    /// reads them, and when there are none. In a grouped list, their titles are the section index.
    public internal(set) var sections: [ContactSection] = []

    /// The requests from people who asked to become contacts that ``searchText`` matches, newest first.
    public internal(set) var receivedRequests: [PersonSummary] = []

    /// The requests the person sent that ``searchText`` matches, newest first.
    public internal(set) var sentRequests: [PersonSummary] = []

    /// The people the person blocked that ``searchText`` matches, in the order they were blocked: contacts by their
    /// names, anyone else by their fingerprint.
    public internal(set) var blockedPeople: [PersonSummary] = []

    /// How many contacts the list holds, whatever the search: blocked ones only when the ``policy`` shows them.
    public internal(set) var contactCount = 0

    /// Whether the store was read, from ``start()``: until then the lists are empty because nothing is read yet.
    public internal(set) var hasLoaded = false

    /// Why the store couldn't be read at the last ``start()``, such as while the device is locked; nil when it was.
    /// Starting again tries again.
    public internal(set) var loadError: ContactsUIError?

    /// What the person typed in the search field; empty while they aren't searching.
    public var searchText = "" {
        didSet { searchTextChanged(from: oldValue) }
    }

    /// The order, grouping and alphabet of the list. A new one shows at once.
    public var policy: ContactListPolicy {
        didSet { policyChanged(from: oldValue) }
    }

    // MARK: Dependencies

    let contacts: ContactStore
    let blocks: BlockList
    let actions: PersonActions
    let image: @Sendable (Fingerprint) -> ImageReference?
    let hasNewKeys: @Sendable (Fingerprint) -> Bool
    let log: Log

    // MARK: Inputs and work under way

    /// What the lists are made from.
    @ObservationIgnored var content = ContactListContent()
    @ObservationIgnored let feed: SnapshotFeed
    @ObservationIgnored let blockFeed: BlockListFeed
    @ObservationIgnored let expiry: RequestExpiryWait
    @ObservationIgnored var isStarted = false
    /// Counts starts and stops, so a start that a stop or another start overtakes leaves the list as it is.
    @ObservationIgnored var runID = 0

    /// Creates a model. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - contacts: The person's contacts and requests.
    ///   - blocks: The app's block list, which the list shows the blocked people of and blocks and unblocks people in,
    ///     each by their fingerprint's `PersonID`: the one the store's `isBlocked` asks, and the app's other screens
    ///     block in, so a block made anywhere shows here at once.
    ///   - delivery: Where the acceptances and requests the actions make go, for the app to deliver.
    ///   - policy: The order, grouping and alphabet of the list; by name, under initials, in the device's language by
    ///     default.
    ///   - clock: The clock that waits for requests to expire. Tests pass one they move by hand.
    ///   - now: The date by the app's clock, the one the store dates requests by. Tests pass their clock's date.
    ///   - image: Each person's picture, for the app's image loader; none by default, when rows show initials. Called
    ///     for every person whenever the lists are made, so keep it quick.
    ///   - hasNewKeys: Whether the app learned that a contact's keys replaced ones it knew, such as from a signed
    ///     announcement of new keys; never by default. Called for every contact whenever the lists are made, so keep
    ///     it quick.
    ///   - log: Where the model writes what it does, under "contacts-ui.list"; nothing by default.
    public init(
        contacts: ContactStore,
        blocks: BlockList,
        delivery: any ContactMessageDelivery,
        policy: ContactListPolicy = ContactListPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        image: @escaping @Sendable (Fingerprint) -> ImageReference? = { _ in nil },
        hasNewKeys: @escaping @Sendable (Fingerprint) -> Bool = { _ in false },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "contacts-ui.list"
        self.contacts = contacts
        self.blocks = blocks
        self.policy = policy
        self.image = image
        self.hasNewKeys = hasNewKeys
        self.log = log
        actions = PersonActions(contacts: contacts, blocks: blocks, delivery: delivery, log: log)
        feed = SnapshotFeed(log: log)
        blockFeed = BlockListFeed(log: log)
        expiry = RequestExpiryWait(stopwatch: Stopwatch(clock), now: now, log: log)
    }

    // MARK: Running

    /// Reads the store and the block list, then follows them until ``stop()``, or until the model goes. Returns once
    /// the lists are in (see ``hasLoaded``), or the store's read failed (see ``loadError``). Calling it again while it
    /// runs does nothing, and a start that a stop overtakes follows nothing.
    ///
    /// Call it as the screen appears, from SwiftUI's `task`.
    public func start() async {
        guard !isStarted else {
            log.debug("Started already")
            return
        }
        isStarted = true
        runID += 1
        let run = runID
        log.notice("The contact list appeared")
        do {
            try await feed.start(contacts) { [weak self] snapshot in
                self?.apply(snapshot)
            }
        } catch {
            guard run == runID else { return }
            isStarted = false
            loadError = ContactsUIError(error)
            return
        }
        guard run == runID else { return }
        blockFeed.start(blocks) { [weak self] in
            await self?.showBlocks()
        }
        loadError = nil
        hasLoaded = true
    }

    /// Stops following the store and the block list. The lists keep what they show; ``start()`` follows them again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        runID += 1
        feed.stop()
        blockFeed.stop()
        expiry.cancel()
        log.notice("The contact list went away")
    }

    // MARK: What the app knows

    /// Shows whether `id`'s person is around, in their row wherever it is; ``NamusKitUI/Presence/hidden`` shows
    /// nothing.
    public func setPresence(_ presence: Presence, for id: Fingerprint) {
        guard content.setPresence(presence, for: id) else { return }
        log.debug("\(redacted: id) shows as \(public: presence.kindName)")
        rebuild()
    }

    /// Makes every row again, asking the app's `image` and `hasNewKeys` again: call it when the app learns a new
    /// picture, or that a contact's keys changed.
    public func reloadPeople() {
        log.debug("Asking the app again about everyone shown")
        rebuild()
    }

    // MARK: Making the lists

    /// Takes the store's contents, and the people the app's block list blocks now, and shows them, and waits for the
    /// first pending request to expire.
    func apply(_ snapshot: ContactStore.Snapshot) {
        let snapshotChanged = content.setSnapshot(snapshot)
        let blocksChanged = content.setBlocks(blocks.snapshot)
        if snapshotChanged || blocksChanged {
            rebuild()
        }
        guard isStarted else { return }
        expiry.wait(until: snapshot.nextExpirationDate) { [weak self] in
            await self?.readAfterExpiry()
        }
    }

    /// Shows the people the app's block list blocks now, then reads the store, which ends any request with someone
    /// blocked: after a block made here, or anywhere else in the app.
    func showBlocks() async {
        if content.setBlocks(blocks.snapshot) {
            rebuild()
        }
        await refresh()
    }

    /// Reads the store and shows what it holds, after an action changed it, so the lists are current as the action
    /// returns.
    ///
    /// - Returns: Whether the store could be read.
    @discardableResult
    func refresh() async -> Bool {
        do {
            apply(try await contacts.snapshot())
            return true
        } catch {
            log.error("Couldn't read the contacts again: \(error)")
            return false
        }
    }

    /// Reads the store once a request's time is up.
    ///
    /// - Returns: The next expiration date the store holds; nil for none, or when it couldn't be read.
    private func readAfterExpiry() async -> Date? {
        guard await refresh() else { return nil }
        return content.snapshot.nextExpirationDate
    }

    /// Makes the lists again from what the model knows.
    func rebuild() {
        let shown = content.shown(policy: policy, searchText: searchText, image: image, hasNewKeys: hasNewKeys)
        if sections != shown.sections { sections = shown.sections }
        if receivedRequests != shown.receivedRequests { receivedRequests = shown.receivedRequests }
        if sentRequests != shown.sentRequests { sentRequests = shown.sentRequests }
        if blockedPeople != shown.blockedPeople { blockedPeople = shown.blockedPeople }
        if contactCount != shown.contactCount { contactCount = shown.contactCount }
        log.debug("""
            Showing \(shown.sections.reduce(0) { $0 + $1.people.count }) of \(shown.contactCount) contact(s) in \
            \(shown.sections.count) section(s), \(shown.receivedRequests.count) request(s) received, \
            \(shown.sentRequests.count) sent, \(shown.blockedPeople.count) blocked
            """)
    }

    private func searchTextChanged(from oldValue: String) {
        guard searchText != oldValue else { return }
        let ordering = ContactOrdering(policy: policy)
        let isSearching = ordering.query(from: searchText) != nil
        if isSearching != (ordering.query(from: oldValue) != nil) {
            log.info("Searching the contacts: \(isSearching)")
        }
        rebuild()
    }

    private func policyChanged(from oldValue: ContactListPolicy) {
        guard policy != oldValue else { return }
        log.notice("""
            The list is now sorted by \(public: String(describing: policy.sorting)), grouped by \
            \(public: String(describing: policy.grouping)), showing blocked contacts: \(policy.showsBlockedContacts)
            """)
        rebuild()
    }
}
