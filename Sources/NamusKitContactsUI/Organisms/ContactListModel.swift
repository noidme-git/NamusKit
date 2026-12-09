import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitUI
import Observation

/// The model behind a contact list: the person's contacts in sections with an index, the requests waiting either
/// way, and the people they blocked, kept up to date from their `ContactStore`, with search and the actions each row
/// offers.
///
/// - **Live.** ``start()`` reads the store and follows it from then on: a request that arrives, a contact renamed or
///   verified elsewhere, a request that expires, each shows at once. Every person is a ``PersonSummary`` ready for
///   NamusKitUI's views.
/// - **Sections.** ``sections`` and ``sectionIndex`` follow the ``policy``: by name or newest first, grouped under
///   initials or not.
/// - **Safety.** A request from someone whose name is like a contact's carries a ``SafetyNotice``: they may be that
///   contact on a new device, or someone passing for them.
/// - **Search.** Set ``searchText`` and every list keeps only the people whose names hold it.
/// - **Actions.** Accept, decline or block a request; take back or resend one the person sent; block, unblock or
///   remove a contact. Each acceptance or request goes to the app's ``ContactMessageDelivery`` as soon as the store
///   saves it.
///
/// ```swift
/// struct ContactsScreen: View {
///     @State private var list: ContactListModel
///
///     init(store: ContactStore, outbox: Outbox, log: Log) {
///         _list = State(initialValue: ContactListModel(contacts: store, delivery: outbox, log: log))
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
/// Tell the model what only the app knows, who is around, with ``setPresence(_:for:)``.
///
/// The model logs under "contacts-ui.list": people only redacted, and never a name, a nickname or what was searched
/// for.
@MainActor
@Observable
public final class ContactListModel {
    // MARK: What the screen shows

    /// The contacts that ``searchText`` matches, in the ``policy``'s order and sections. Empty until ``start()``
    /// reads them, and when there are none.
    public internal(set) var sections: [ContactSection] = []

    /// The titles of ``sections``, for a section index; empty when the list isn't grouped.
    public internal(set) var sectionIndex: [String] = []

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
    public internal(set) var loadError: PeopleError?

    /// What the person typed in the search field; empty while they aren't searching.
    public var searchText = "" {
        didSet { searchTextChanged(from: oldValue) }
    }

    /// The order, grouping and alphabet of the list.
    public var policy: ContactListPolicy {
        didSet { policyChanged(from: oldValue) }
    }

    // MARK: Dependencies

    let contacts: ContactStore
    let handoff: MessageHandoff
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let image: @Sendable (Fingerprint) -> ImageReference?
    let log: Log

    // MARK: Inputs and work under way

    /// What the lists are made from.
    @ObservationIgnored var content = ContactListContent()
    @ObservationIgnored let feed: SnapshotFeed
    @ObservationIgnored var isStarted = false
    /// Counts starts and stops, so work a start began stops once the model stops, or starts again.
    @ObservationIgnored var runID = 0
    /// The wait for the first pending request to expire.
    @ObservationIgnored var expiryTask: Task<Void, Never>?
    /// The expiration date ``expiryTask`` waits for.
    @ObservationIgnored var awaitedExpiration: Date?

    /// How long after a request's expiration date the model reads the store again, so a store whose clock runs a
    /// little behind has ended it by then.
    static let expiryMargin = Duration.seconds(1)

    /// Creates a model. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - contacts: The person's contacts, requests and blocks.
    ///   - delivery: Where the acceptances and requests the actions make go, for the app to deliver.
    ///   - policy: The order, grouping and alphabet of the list; by name, under initials, in the device's language by
    ///     default.
    ///   - clock: The clock that waits for requests to expire. Tests pass one they move by hand.
    ///   - now: The date by the app's clock, the one the store dates requests by. Tests pass their clock's date.
    ///   - image: Each person's picture, for the app's image loader; none by default, when rows show initials. Called
    ///     for every person whenever the lists are made, so keep it quick.
    ///   - log: Where the model writes what it does, under "contacts-ui.list"; nothing by default.
    public init(
        contacts: ContactStore,
        delivery: any ContactMessageDelivery,
        policy: ContactListPolicy = ContactListPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        image: @escaping @Sendable (Fingerprint) -> ImageReference? = { _ in nil },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "contacts-ui.list"
        self.contacts = contacts
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        self.image = image
        self.log = log
        handoff = MessageHandoff(delivery: delivery, log: log)
        feed = SnapshotFeed(log: log)
    }

    isolated deinit {
        expiryTask?.cancel()
    }

    // MARK: Running

    /// Reads the store, then follows it until ``stop()``, or until the model goes. Returns once the lists are in
    /// (see ``hasLoaded``), or the read failed (see ``loadError``). Calling it again while it runs does nothing, and a
    /// start that a stop overtakes follows nothing.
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
            loadError = PeopleError(error)
            return
        }
        guard run == runID else {
            feed.stop()
            return
        }
        loadError = nil
        hasLoaded = true
    }

    /// Stops following the store. The lists keep what they show; ``start()`` follows it again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        runID += 1
        feed.stop()
        expiryTask?.cancel()
        expiryTask = nil
        awaitedExpiration = nil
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

    // MARK: Making the lists

    /// Takes the store's contents and shows them, and waits for the first pending request to expire.
    func apply(_ snapshot: ContactStore.Snapshot) {
        if content.setSnapshot(snapshot) {
            rebuild()
        }
        waitForExpiry(of: snapshot.nextExpirationDate)
    }

    /// Reads the store and shows what it holds, after an action changed it, so the lists are current as the action
    /// returns.
    func refresh() async {
        do {
            apply(try await contacts.snapshot())
        } catch {
            log.error("Couldn't read the contacts again: \(error)")
        }
    }

    /// Makes the lists again from what the model knows.
    func rebuild() {
        let shown = content.shown(policy: policy, searchText: searchText, image: image)
        if sections != shown.sections { sections = shown.sections }
        if sectionIndex != shown.sectionIndex { sectionIndex = shown.sectionIndex }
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
        let isSearching = ContactOrdering.query(from: searchText) != nil
        if isSearching != (ContactOrdering.query(from: oldValue) != nil) {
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

    // MARK: Expiry

    /// Waits until `date`, the first pending request's expiration date, then reads the store, which ends the request
    /// and shows it gone. A new date replaces the wait; the same one keeps it.
    private func waitForExpiry(of date: Date?) {
        guard isStarted, date != awaitedExpiration else { return }
        expiryTask?.cancel()
        expiryTask = nil
        awaitedExpiration = date
        guard let date else { return }
        let delay = max(Duration.time(until: date, from: now()) + Self.expiryMargin, .zero)
        log.debug("Waiting \(delay) for a request to expire")
        let run = runID
        expiryTask = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            await self?.requestExpired(at: date, run: run)
        }
    }

    /// Reads the store once a request's time is up.
    private func requestExpired(at date: Date, run: Int) async {
        guard run == runID else { return }
        log.debug("A request's time is up: reading the contacts again")
        await refresh()
        if content.snapshot.nextExpirationDate == date {
            log.warning("A request outlived its expiration date: the store's clock may run behind the app's")
        }
    }
}
