import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitUI
import Observation

/// The model behind inviting people and being invited: the person's own invites to share, as a link or a code on the
/// screen, and someone else's invite or contact card they received.
///
/// - **A link.** ``makeLink()`` signs an invite that lasts the ``policy``'s link lifetime, in the app's
///   ``format``: share its URL. ``link`` turns ``InviteLinkState/expired(_:)`` when its time is up.
/// - **A code.** ``startShowingCode()`` shows a short-lived invite for someone standing there to scan, and a new one
///   each time it expires. If the policy says so, a request that comes with it is accepted at once, unless its name
///   is like a contact's, and the code is used up: a new one takes its place. ``recentlyAdded`` names whoever was
///   added, and ``codeError`` says when something kept that from going as it should.
/// - **Someone's invite.** `receive(_:inPerson:)` reads a link, or the text of a scanned code, and checks it;
///   `receive(_:)` takes a ``ContactCard`` someone passed on. ``received`` shows who it's from, with a warning when
///   their name is like a contact's; ``sendRequest()`` asks them, and the request goes to the app's
///   ``ContactMessageDelivery``.
///
/// ```swift
/// let invites = InviteModel(
///     identity: identity,
///     profile: profile,
///     contacts: store,
///     blocks: blocks.reader,
///     format: links,
///     delivery: outbox
/// )
/// let link = try invites.makeLink()
/// ```
///
/// The model logs under "contacts-ui.invites": people and invites only redacted, and never a name, a link or a code.
@MainActor
@Observable
public final class InviteModel {
    // MARK: What the screen shows

    /// The person's latest link to share: not made yet, ready, or expired.
    public internal(set) var link: InviteLinkState = .notMade

    /// The code on the screen while ``isShowingCode``; ``InviteLinkState/notMade`` while none shows.
    public internal(set) var code: InviteLinkState = .notMade

    /// Whether a code shows, from ``startShowingCode()`` until ``stopShowingCode()``.
    public internal(set) var isShowingCode = false

    /// The person a request with the code on the screen added last; nil until someone is.
    public internal(set) var recentlyAdded: PersonSummary?

    /// What kept the code on the screen from working as the ``policy`` says; nil while it works:
    ///
    /// - ``ContactsUIError/storageFailed``: the contacts couldn't be read, so requests with the code wait for the
    ///   person's answer. The model tries again with each new code.
    /// - ``ContactsUIError/deliveryFailed``: ``recentlyAdded`` is a contact, but the acceptance couldn't be handed
    ///   over; they get it when they ask again.
    /// - ``ContactsUIError/inviteNotMade``: no new code could be made.
    public internal(set) var codeError: ContactsUIError?

    /// Someone else's invite or contact card the person received, until ``dismissReceived()``; nil while there's none.
    public internal(set) var received: ReceivedInvite?

    /// What the person's new invites tell people about them. Invites made already keep what they carry.
    public var profile: Profile {
        didSet { profileChanged(from: oldValue) }
    }

    /// How the app's invite links look.
    public let format: InviteLinkFormat

    /// How long links and codes last, and whether a request with the shown code is accepted at once. New lifetimes
    /// apply to the links and codes made after; whether requests are accepted applies at once.
    public var policy: InvitePolicy {
        didSet { policyChanged(from: oldValue) }
    }

    // MARK: Dependencies

    let identity: Identity
    let contacts: ContactStore
    let blocks: BlockList.Reader
    let handoff: MessageHandoff
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let image: @Sendable (Fingerprint) -> ImageReference?
    let log: Log

    // MARK: Work under way

    @ObservationIgnored let feed: SnapshotFeed
    /// Counts the times a code started and stopped showing, so work begun for one showing stops with it.
    @ObservationIgnored var runID = 0
    /// The wait for the link to expire.
    @ObservationIgnored var linkTask: Task<Void, Never>?
    /// The wait for the code to expire.
    @ObservationIgnored var codeTask: Task<Void, Never>?
    /// The codes shown since the code started showing that no request has used yet.
    @ObservationIgnored var unusedCodes: Set<UUID> = []

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - identity: The person's identity, which signs their invites.
    ///   - profile: What their invites tell people about them; nothing by default. Change it with ``profile``.
    ///   - contacts: The person's contacts and requests.
    ///   - blocks: What the app's block list blocks, which shows whether the person blocked whoever an invite or a card
    ///     is from, by their fingerprint's `PersonID`: the reader of the list the store's `isBlocked` asks.
    ///   - format: How the app's invite links look.
    ///   - delivery: Where the requests and acceptances the model makes go, for the app to deliver.
    ///   - policy: How long links and codes last, and whether a request with the shown code is accepted at once; by
    ///     default, links last 7 days, codes 5 minutes, and every request waits for the person's answer.
    ///   - clock: The clock that waits for links and codes to expire. Tests pass one they move by hand.
    ///   - now: The date by the app's clock, which invites are dated and checked by. Tests pass their clock's date.
    ///   - image: Each person's picture, for the app's image loader; none by default.
    ///   - log: Where the model writes what it does, under "contacts-ui.invites"; nothing by default.
    public init(
        identity: Identity,
        profile: Profile = Profile(),
        contacts: ContactStore,
        blocks: BlockList.Reader,
        format: InviteLinkFormat,
        delivery: any ContactMessageDelivery,
        policy: InvitePolicy = InvitePolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        image: @escaping @Sendable (Fingerprint) -> ImageReference? = { _ in nil },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "contacts-ui.invites"
        self.identity = identity
        self.profile = profile
        self.contacts = contacts
        self.blocks = blocks
        self.format = format
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        self.image = image
        self.log = log
        handoff = MessageHandoff(delivery: delivery, log: log)
        feed = SnapshotFeed(log: log)
    }

    isolated deinit {
        linkTask?.cancel()
        codeTask?.cancel()
    }

    // MARK: A link

    /// Makes a new link that lasts the ``policy``'s link lifetime, and shows it as ``link``, in place of the one
    /// before, which keeps working until it expires.
    ///
    /// - Returns: The link, to share.
    /// - Throws: ``ContactsUIError/inviteNotMade`` if the invite couldn't be signed, which isn't expected.
    @discardableResult
    public func makeLink() throws(ContactsUIError) -> InviteLink {
        let made = try makeInvite(lasting: policy.linkLifetime)
        link = .ready(made)
        linkTask?.cancel()
        linkTask = expiryWait(for: made) { [weak self] in
            guard let self, link.link == made else { return }
            link = link.updated(at: now())
            log.debug("The invite link \(redacted: made.id) expired")
        }
        log.info("Made an invite link \(redacted: made.id) that lasts \(policy.linkLifetime)")
        return made
    }

    // MARK: Settings

    private func profileChanged(from oldValue: Profile) {
        guard profile != oldValue else { return }
        log.notice("Changed what new invites tell people")
    }

    private func policyChanged(from oldValue: InvitePolicy) {
        guard policy != oldValue else { return }
        log.notice("""
            Links now last \(policy.linkLifetime), codes \(policy.codeLifetime); requests with the shown code are \
            accepted at once: \(policy.acceptsRequestsFromShownCode)
            """)
        let accepts = policy.acceptsRequestsFromShownCode
        guard accepts != oldValue.acceptsRequestsFromShownCode, isShowingCode else { return }
        if accepts {
            Task { [weak self] in
                await self?.followRequestsWithCode()
            }
        } else {
            feed.stop()
            if codeError == .storageFailed {
                codeError = nil
            }
        }
    }

    // MARK: Making invites

    /// A new invite, signed by the person's identity with their ``profile``, that lasts `lifetime`.
    func makeInvite(lasting lifetime: Duration) throws(ContactsUIError) -> InviteLink {
        let expirationDate = now().addingTimeInterval(lifetime.timeInterval)
        do {
            let invite = try Invite(signedBy: identity, profile: profile, expirationDate: expirationDate)
            return InviteLink(invite, format: format)
        } catch {
            log.error("Couldn't make an invite: \(error)")
            throw ContactsUIError(error)
        }
    }

    /// A wait that calls `expired` once `link` expires, unless it's cancelled first.
    func expiryWait(for link: InviteLink, expired: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        let delay = max(Duration.time(until: link.expirationDate, from: now()), .zero)
        return Task { [stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            expired()
        }
    }

    /// How a screen shows whoever `card` is about, given the store's contents and the app's block list: a contact
    /// already, a request either way, or a stranger, warned about when their name is like a contact's.
    func person(for card: ContactCard, in snapshot: ContactStore.Snapshot) -> PersonSummary {
        let id = card.id
        let isBlocked = blocks.isBlocked(PersonID(id))
        if let contact = snapshot.contacts.first(where: { $0.id == id }) {
            return PersonSummary(contact, isBlocked: isBlocked, image: image(id))
        }
        let direction = snapshot.requests.first { $0.id == id }?.direction
        let relationship: PersonSummary.Relationship = switch direction {
        case .incoming: .requestReceived
        case .outgoing: .requestSent
        case nil: .stranger
        }
        return PersonSummary(
            card.publicIdentity,
            profile: card.profile,
            relationship: relationship,
            isBlocked: isBlocked,
            image: image(id),
            notice: LookalikeCheck(contacts: snapshot.contacts).notice(for: card.profile.name, from: id)
        )
    }
}
