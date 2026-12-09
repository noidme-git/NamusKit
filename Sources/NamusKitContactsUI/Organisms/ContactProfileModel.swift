import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitUI
import Observation

/// The model behind one person's profile: who they are, the safety number to compare with them, and what the person
/// viewing can do: verify them, give them a nickname, mute, block or remove them, and share them.
///
/// - **Live.** ``start()`` reads the store and follows it: a nickname, a verification or a block made elsewhere shows
///   at once. The profile works for anyone the store knows: a contact, someone in a request either way, or a blocked
///   stranger.
/// - **Safety number.** ``safetyNumber`` is worked out off the main actor once the person's keys are known: compare it
///   with theirs, then ``markVerified()``.
/// - **Keys changed.** Set ``hasNewKeys`` when the app learns this contact's keys replaced ones it knew; until the
///   person verifies the new ones, the ``person``'s ``PersonSummary/notice`` says so.
/// - **Mute.** Through the app's ``MuteSettings``, for a while or until unmuted; a mute that ends while the profile
///   shows, shows ended on time.
/// - **Share.** ``share()`` gives the ``ContactCard`` to pass on: by default only for a contact whose keys the person
///   checked, so a passed-on card can be trusted as far as the person's own check goes.
///
/// ```swift
/// struct ProfileScreen: View {
///     @State private var profile: ContactProfileModel
///
///     var body: some View {
///         Form {
///             if let person = profile.person {
///                 Text(person.name)
///             }
///             if let number = profile.safetyNumber {
///                 Text(number.formatted())
///             }
///             Button("Mark as verified") { Task { try? await profile.markVerified() } }
///         }
///         .task { await profile.start() }
///         .onDisappear { profile.stop() }
///     }
/// }
/// ```
///
/// The model logs under "contacts-ui.profile": the person only redacted, and never a name, a nickname or the safety
/// number.
@MainActor
@Observable
public final class ContactProfileModel {
    // MARK: What the screen shows

    /// The fingerprint of the person the profile is about.
    public let id: Fingerprint

    /// How the screen shows them; nil until ``start()`` reads the store, and while the store knows nothing of them,
    /// as once a stranger is unblocked or a contact who wasn't asked anything is removed.
    public internal(set) var person: PersonSummary?

    /// The nickname the person gave them, for a field to change it; nil for none, and for anyone who isn't a contact.
    public internal(set) var nickname: String?

    /// When they became a contact; nil for anyone who isn't one.
    public internal(set) var dateAdded: Date?

    /// The safety number of the person's identity and theirs, to compare with the one on their device; nil until
    /// their keys are known and it's worked out.
    public internal(set) var safetyNumber: SafetyNumber?

    /// Whether the person blocked them.
    public internal(set) var isBlocked = false

    /// When the person's mute on them ends: `Date.distantFuture` for one that doesn't; nil while they aren't muted.
    public internal(set) var muteEnd: Date?

    /// Whether the store was read, from ``start()``.
    public internal(set) var hasLoaded = false

    /// Why the store couldn't be read at the last ``start()``; nil when it was. Starting again tries again.
    public internal(set) var loadError: PeopleError?

    /// Whether the app learned that this contact's keys replaced ones it knew, such as from a signed announcement of
    /// new keys. While it's true and the contact isn't verified, ``person`` carries a
    /// ``SafetyNotice/Reason/keysChanged`` notice; ``markVerified()`` sets it back to false.
    public var hasNewKeys: Bool {
        didSet { hasNewKeysChanged(from: oldValue) }
    }

    /// Whether ``share()`` passes on contacts whose keys the person hasn't checked.
    public let sharesUnverifiedContacts: Bool

    /// Whether they're one of the person's contacts.
    public var isContact: Bool {
        contact != nil
    }

    /// Whether they're a contact whose keys the person checked.
    public var isVerified: Bool {
        contact?.isVerified ?? false
    }

    /// Whether the person muted them.
    public var isMuted: Bool {
        muteEnd != nil
    }

    /// Whether ``share()`` gives a card now: for a contact, verified unless the app shares unverified contacts.
    public var canShare: Bool {
        isContact && (isVerified || sharesUnverifiedContacts)
    }

    // MARK: Dependencies

    let ownIdentity: PublicIdentity
    let contacts: ContactStore
    let mutes: any MuteSettings
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let image: @Sendable (Fingerprint) -> ImageReference?
    let log: Log

    // MARK: Inputs and work under way

    /// The contact, as last read; nil when they aren't one.
    var contact: Contact?
    /// The pending request with them, either way, as last read.
    @ObservationIgnored var request: ContactRequest?
    /// The warning their request carries, worked out when the store's contents change.
    @ObservationIgnored var requestNotice: SafetyNotice?
    /// The store's contents, as last read.
    @ObservationIgnored var snapshot: ContactStore.Snapshot?
    @ObservationIgnored var presence: Presence = .hidden
    @ObservationIgnored let feed: SnapshotFeed
    @ObservationIgnored var isStarted = false
    @ObservationIgnored var runID = 0
    /// The work that's finding the safety number.
    @ObservationIgnored var safetyNumberTask: Task<Void, Never>?
    /// The wait for the mute to end.
    @ObservationIgnored var muteTask: Task<Void, Never>?

    /// Creates a model of `id`'s profile. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - id: The fingerprint of the person the profile is about.
    ///   - ownIdentity: The person's own public identity, for the safety number.
    ///   - contacts: The person's contacts, requests and blocks.
    ///   - mutes: Where the app keeps whom the person muted.
    ///   - sharesUnverifiedContacts: Whether ``share()`` passes on contacts whose keys the person hasn't checked; false
    ///     by default.
    ///   - hasNewKeys: Whether the app knows this contact's keys replaced ones it knew; false by default.
    ///   - clock: The clock that waits for a mute to end. Tests pass one they move by hand.
    ///   - now: The date by the app's clock, which mutes end by. Tests pass their clock's date.
    ///   - image: The person's picture, for the app's image loader; none by default.
    ///   - log: Where the model writes what it does, under "contacts-ui.profile"; nothing by default.
    public init(
        id: Fingerprint,
        ownIdentity: PublicIdentity,
        contacts: ContactStore,
        mutes: any MuteSettings,
        sharesUnverifiedContacts: Bool = false,
        hasNewKeys: Bool = false,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        image: @escaping @Sendable (Fingerprint) -> ImageReference? = { _ in nil },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "contacts-ui.profile"
        self.id = id
        self.ownIdentity = ownIdentity
        self.contacts = contacts
        self.mutes = mutes
        self.sharesUnverifiedContacts = sharesUnverifiedContacts
        self.hasNewKeys = hasNewKeys
        stopwatch = Stopwatch(clock)
        self.now = now
        self.image = image
        self.log = log
        feed = SnapshotFeed(log: log)
    }

    isolated deinit {
        safetyNumberTask?.cancel()
        muteTask?.cancel()
    }

    // MARK: Running

    /// Reads the store and the mute, works out the safety number, then follows the store until ``stop()``, or until
    /// the model goes. Returns once the profile is in (see ``hasLoaded``), or the read failed (see ``loadError``).
    /// Calling it again while it runs does nothing.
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
        log.notice("The profile of \(redacted: id) appeared")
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
        await loadMute()
        await safetyNumberTask?.value
        guard run == runID else { return }
        loadError = nil
        hasLoaded = true
    }

    /// Stops following the store and waiting for the mute to end. What the profile shows stays; ``start()`` follows
    /// again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        runID += 1
        feed.stop()
        muteTask?.cancel()
        muteTask = nil
        log.notice("The profile of \(redacted: id) went away")
    }

    /// Shows whether the person is around; ``NamusKitUI/Presence/hidden`` shows nothing.
    public func setPresence(_ presence: Presence) {
        guard presence != self.presence else { return }
        self.presence = presence
        log.debug("\(redacted: id) shows as \(public: presence.kindName)")
        rebuild()
    }

    // MARK: Making the profile

    /// Takes the store's contents and shows what they hold about the person.
    func apply(_ snapshot: ContactStore.Snapshot) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        let found = snapshot.contacts.first { $0.id == id }
        if contact != found { contact = found }
        request = snapshot.requests.first { $0.id == id }
        requestNotice = request?.direction == .incoming
            ? LookalikeCheck(contacts: snapshot.contacts).notice(for: request?.profile.name, from: id)
            : nil
        let blocked = snapshot.blockedIDs.contains(id)
        if isBlocked != blocked { isBlocked = blocked }
        if nickname != found?.nickname { nickname = found?.nickname }
        if dateAdded != found?.dateAdded { dateAdded = found?.dateAdded }
        rebuild()
        if let theirs = found?.publicIdentity ?? request?.publicIdentity {
            workOutSafetyNumber(with: theirs)
        }
    }

    /// Reads the store and shows what it holds, after an action changed it.
    func refresh() async {
        do {
            apply(try await contacts.snapshot())
        } catch {
            log.error("Couldn't read the contacts again: \(error)")
        }
    }

    /// Makes ``person`` again from what the model knows.
    func rebuild() {
        let picture = image(id)
        let made: PersonSummary? = if let contact {
            PersonSummary(
                contact,
                isBlocked: isBlocked,
                image: picture,
                presence: presence,
                notice: keysNotice(contact)
            )
        } else if let request {
            PersonSummary(request, isBlocked: isBlocked, image: picture, presence: presence, notice: requestNotice)
        } else if isBlocked {
            PersonSummary(stranger: id, isBlocked: true, image: picture, presence: presence)
        } else {
            nil
        }
        guard made != person else { return }
        person = made
        log.debug("""
            Showing \(redacted: id) as \(public: made.map { String(describing: $0.relationship) } ?? "unknown"), \
            blocked: \(isBlocked), with a notice: \(made?.notice != nil)
            """)
    }

    /// The warning that `contact`'s keys changed, while the app says they did and the person hasn't verified them.
    private func keysNotice(_ contact: Contact) -> SafetyNotice? {
        guard hasNewKeys, !contact.isVerified else { return nil }
        return SafetyNotice(reason: .keysChanged, contactID: contact.id, contactName: contact.displayName)
    }

    private func hasNewKeysChanged(from oldValue: Bool) {
        guard hasNewKeys != oldValue else { return }
        log.notice("\(redacted: id) has new keys: \(hasNewKeys)")
        rebuild()
    }

    // MARK: Safety number

    /// Works out the safety number with `theirs`, off the main actor, unless it's known or under way.
    private func workOutSafetyNumber(with theirs: PublicIdentity) {
        guard safetyNumber == nil, safetyNumberTask == nil else { return }
        let ownIdentity = ownIdentity
        safetyNumberTask = Task { [weak self] in
            let number = await Self.safetyNumber(between: ownIdentity, and: theirs)
            guard let self, !Task.isCancelled else { return }
            safetyNumber = number
            log.debug("Worked out the safety number with \(redacted: id)")
        }
    }

    /// The safety number of two identities, worked out away from the caller's actor: it takes thousands of rounds of
    /// hashing.
    @concurrent
    nonisolated static func safetyNumber(
        between first: PublicIdentity,
        and second: PublicIdentity
    ) async -> SafetyNumber {
        SafetyNumber(between: first, and: second)
    }

    // MARK: Mute

    /// Reads the mute on the person.
    private func loadMute() async {
        do {
            let end = try await mutes.muteEnd(for: id)
            setMuteEnd(end)
            log.debug("Read the mute on \(redacted: id): muted: \(end != nil)")
        } catch {
            log.error("Couldn't read the mute on \(redacted: id): \(error)")
        }
    }

    /// Shows the mute ending at `end`, and waits for it to end while the profile shows.
    func setMuteEnd(_ end: Date?) {
        muteEnd = end
        muteTask?.cancel()
        muteTask = nil
        guard let end, end != .distantFuture, isStarted else { return }
        let delay = max(Duration.time(until: end, from: now()), .zero)
        let run = runID
        muteTask = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            self?.muteEnded(at: end, run: run)
        }
    }

    /// Shows the mute ended, if it's still the one that ended at `end`.
    private func muteEnded(at end: Date, run: Int) {
        guard run == runID, muteEnd == end else { return }
        muteEnd = nil
        log.debug("The mute on \(redacted: id) ended")
    }
}
