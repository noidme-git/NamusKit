import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitNotifications
import NamusKitUI
import Observation

/// The model behind one person's profile: who they are, the safety number to compare with them, and what the person
/// viewing can do: answer or take back a request, verify them, give them a nickname, mute, block or remove them, and
/// share them.
///
/// - **Live.** ``start()`` reads the store and the app's `BlockList` and follows them: a nickname, a verification or
///   a block made elsewhere, or a request that expires, shows at once. The profile works for anyone the store knows,
///   a contact or someone in a request either way, and for a stranger the person blocked.
/// - **Requests.** Accept or decline theirs, or take back or resend the person's, with the same rules as the contact
///   list: each acceptance or request goes to the app's ``ContactMessageDelivery``.
/// - **Safety number.** ``safetyNumber`` is worked out off the main actor once the person's keys are known: compare it
///   with theirs, then ``markVerified()``.
/// - **Keys changed.** While the app's `hasNewKeys` says this contact's keys replaced ones it knew, and the person
///   hasn't verified them, the ``person``'s ``PersonSummary/notice`` says so.
/// - **Mute.** In the app's `MuteList` from NamusKitNotifications, the one its notifications follow: for a while or
///   until unmuted, the person's mute covers every notification about them, in every conversation. A mute that ends
///   while the profile shows, shows ended on time. An app with no mute list leaves ``canMute`` false.
/// - **Share.** ``share()`` gives the ``ContactCard`` to pass on: by default only for a contact whose keys the person
///   checked (see ``ContactProfilePolicy``).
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
///             Button("Mark as Verified") { Task { try? await profile.markVerified() } }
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

    /// Whether the person blocked them, in the app's block list.
    public internal(set) var isBlocked = false

    /// When the person's mute on them ends: `Date.distantFuture` for one that doesn't; nil while they aren't muted.
    public internal(set) var muteEnd: Date?

    /// Whether the store was read, from ``start()``.
    public internal(set) var hasLoaded = false

    /// Why the store couldn't be read at the last ``start()``; nil when it was. Starting again tries again.
    public internal(set) var loadError: ContactsUIError?

    /// What the app chose about sharing. A new one applies at once.
    public var policy: ContactProfilePolicy {
        didSet { policyChanged(from: oldValue) }
    }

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

    /// Whether the app keeps mutes, so ``mute(for:)`` and ``unmute()`` work.
    public var canMute: Bool {
        mutes != nil
    }

    /// Whether ``share()`` gives a card now: for a contact, verified unless the ``policy`` shares unverified contacts.
    public var canShare: Bool {
        isContact && (isVerified || policy.sharesUnverifiedContacts)
    }

    // MARK: Dependencies

    let ownIdentity: PublicIdentity
    let contacts: ContactStore
    let blocks: BlockList
    let actions: PersonActions
    let mutes: MuteList?
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let image: @Sendable (Fingerprint) -> ImageReference?
    let hasNewKeys: @Sendable (Fingerprint) -> Bool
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
    @ObservationIgnored let blockFeed: BlockListFeed
    @ObservationIgnored let expiry: RequestExpiryWait
    @ObservationIgnored var isStarted = false
    /// Counts starts and stops, so a start that a stop or another start overtakes leaves the profile as it is.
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
    ///   - contacts: The person's contacts and requests.
    ///   - blocks: The app's block list, which the profile blocks and unblocks the person in by their fingerprint's
    ///     `PersonID`: the one the store's `isBlocked` asks, and the app's other screens block in, so a block made
    ///     anywhere shows here at once.
    ///   - delivery: Where the acceptances and requests the actions make go, for the app to deliver.
    ///   - mutes: The app's mute list, which the profile mutes the person in by their fingerprint's `PersonID`: the
    ///     one the app's notifier follows. None by default, when nobody can be muted.
    ///   - policy: Whether sharing passes on unverified contacts; not by default.
    ///   - clock: The clock that waits for a mute to end, and for a request to expire. Tests pass one they move by
    ///     hand.
    ///   - now: The date by the app's clock, which mutes end and the store dates requests by. Tests pass their
    ///     clock's date.
    ///   - image: The person's picture, for the app's image loader; none by default.
    ///   - hasNewKeys: Whether the app learned that a contact's keys replaced ones it knew, such as from a signed
    ///     announcement of new keys; never by default.
    ///   - log: Where the model writes what it does, under "contacts-ui.profile"; nothing by default.
    public init(
        id: Fingerprint,
        ownIdentity: PublicIdentity,
        contacts: ContactStore,
        blocks: BlockList,
        delivery: any ContactMessageDelivery,
        mutes: MuteList? = nil,
        policy: ContactProfilePolicy = ContactProfilePolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        image: @escaping @Sendable (Fingerprint) -> ImageReference? = { _ in nil },
        hasNewKeys: @escaping @Sendable (Fingerprint) -> Bool = { _ in false },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "contacts-ui.profile"
        self.id = id
        self.ownIdentity = ownIdentity
        self.contacts = contacts
        self.blocks = blocks
        self.mutes = mutes
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        self.image = image
        self.hasNewKeys = hasNewKeys
        self.log = log
        actions = PersonActions(contacts: contacts, blocks: blocks, delivery: delivery, log: log)
        feed = SnapshotFeed(log: log)
        blockFeed = BlockListFeed(log: log)
        expiry = RequestExpiryWait(stopwatch: stopwatch, now: now, log: log)
    }

    isolated deinit {
        safetyNumberTask?.cancel()
        muteTask?.cancel()
    }

    // MARK: Running

    /// Reads the store, the block list and the mute, works out the safety number, then follows the store and the
    /// block list until ``stop()``, or until the model goes. Returns once the profile is in (see ``hasLoaded``), or the
    /// store's read failed (see ``loadError``). Calling it again while it runs does nothing, and a start that a stop
    /// overtakes follows nothing.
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
            loadError = ContactsUIError(error)
            return
        }
        guard run == runID else { return }
        blockFeed.start(blocks) { [weak self] in
            await self?.showBlocks()
        }
        await loadMute()
        await safetyNumberTask?.value
        guard run == runID else { return }
        loadError = nil
        hasLoaded = true
    }

    /// Stops following the store and the block list, and waiting for the mute to end. What the profile shows stays;
    /// ``start()`` follows again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        runID += 1
        feed.stop()
        blockFeed.stop()
        expiry.cancel()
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

    /// Makes ``person`` again, asking the app's `image` and `hasNewKeys` again: call it when the app learns a new
    /// picture, or that the contact's keys changed.
    public func reloadPerson() {
        log.debug("Asking the app again about \(redacted: id)")
        rebuild()
    }

    // MARK: Making the profile

    /// Takes the store's contents, and whether the app's block list blocks the person now, and shows what they hold
    /// about the person, and waits for the first pending request to expire.
    func apply(_ snapshot: ContactStore.Snapshot) {
        let blocked = blocks.isBlocked(PersonID(id))
        if snapshot != self.snapshot || blocked != isBlocked {
            if isBlocked != blocked { isBlocked = blocked }
            show(snapshot)
        }
        guard isStarted else { return }
        expiry.wait(until: snapshot.nextExpirationDate) { [weak self] in
            await self?.readAfterExpiry()
        }
    }

    /// Shows what `snapshot` holds about the person.
    private func show(_ snapshot: ContactStore.Snapshot) {
        self.snapshot = snapshot
        let found = snapshot.contacts.first { $0.id == id }
        if contact != found { contact = found }
        request = snapshot.requests.first { $0.id == id }
        requestNotice = request?.direction == .incoming
            ? LookalikeCheck(contacts: snapshot.contacts).notice(for: request?.profile.name, from: id)
            : nil
        if nickname != found?.nickname { nickname = found?.nickname }
        if dateAdded != found?.dateAdded { dateAdded = found?.dateAdded }
        rebuild()
        if let theirs = found?.publicIdentity ?? request?.publicIdentity {
            workOutSafetyNumber(with: theirs)
        }
    }

    /// Shows whether the app's block list blocks the person now, then reads the store, which ends a request with them
    /// once they're blocked: after a block made here, or anywhere else in the app.
    func showBlocks() async {
        let blocked = blocks.isBlocked(PersonID(id))
        if blocked != isBlocked {
            isBlocked = blocked
            rebuild()
        }
        await refresh()
    }

    /// Reads the store and shows what it holds, after an action changed it.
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
        return snapshot?.nextExpirationDate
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
                notice: SafetyNotice(keysOf: contact, changed: hasNewKeys(id))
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

    private func policyChanged(from oldValue: ContactProfilePolicy) {
        guard policy != oldValue else { return }
        log.notice("Sharing unverified contacts: \(policy.sharesUnverifiedContacts)")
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
}
