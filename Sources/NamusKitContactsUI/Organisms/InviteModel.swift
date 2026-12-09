import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitUI
import Observation

/// The model behind inviting people and being invited: the person's own invites to share, as a link or a code on the
/// screen, and someone else's invite they opened.
///
/// - **A link.** ``makeLink()`` signs an invite that lasts the ``policy``'s link lifetime, in the app's
///   ``format``: share its URL. ``link`` turns ``InviteLinkState/expired(_:)`` when its time is up.
/// - **A code.** ``startShowingCode()`` shows a short-lived invite for someone standing there to scan, and a new one
///   each time it expires. A request that comes with it is accepted at once, if the policy says so, and the code is
///   then used up: a new one takes its place. ``recentlyAdded`` names whoever was added.
/// - **Someone's invite.** `open(_:inPerson:)` reads a link, or the text of a scanned code, and checks it; ``opened``
///   shows who it's from, with a warning when their name is like a contact's; ``sendRequest()`` asks them, and the
///   request goes to the app's ``ContactMessageDelivery``.
///
/// ```swift
/// let invites = InviteModel(identity: identity, profile: profile, contacts: store, format: links, delivery: outbox)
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

    /// Someone else's invite the person opened, until ``dismissOpened()``; nil while none is open.
    public internal(set) var opened: OpenedInvite?

    /// What the person's new invites tell people about them. Invites made already keep what they carry.
    public var profile: Profile {
        didSet { profileChanged(from: oldValue) }
    }

    /// How the app's invite links look.
    public let format: InviteLinkFormat

    /// How long links and codes last, and whether a request with the shown code is accepted at once.
    public let policy: InvitePolicy

    // MARK: Dependencies

    let identity: Identity
    let contacts: ContactStore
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
    ///   - contacts: The person's contacts, requests and blocks.
    ///   - format: How the app's invite links look.
    ///   - delivery: Where the requests and acceptances the model makes go, for the app to deliver.
    ///   - policy: How long links and codes last, and whether a request with the shown code is accepted at once.
    ///   - clock: The clock that waits for links and codes to expire. Tests pass one they move by hand.
    ///   - now: The date by the app's clock, which invites are dated and checked by. Tests pass their clock's date.
    ///   - image: Each person's picture, for the app's image loader; none by default.
    ///   - log: Where the model writes what it does, under "contacts-ui.invites"; nothing by default.
    public init(
        identity: Identity,
        profile: Profile = Profile(),
        contacts: ContactStore,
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
    /// - Throws: ``PeopleError/inviteNotMade`` if the invite couldn't be signed, which isn't expected.
    @discardableResult
    public func makeLink() throws(PeopleError) -> InviteLink {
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

    // MARK: Profile

    private func profileChanged(from oldValue: Profile) {
        guard profile != oldValue else { return }
        log.notice("Changed what new invites tell people")
    }

    // MARK: Making invites

    /// A new invite, signed by the person's identity with their ``profile``, that lasts `lifetime`.
    func makeInvite(lasting lifetime: Duration) throws(PeopleError) -> InviteLink {
        let expirationDate = now().addingTimeInterval(lifetime.timeInterval)
        do {
            let invite = try Invite(signedBy: identity, profile: profile, expirationDate: expirationDate)
            return InviteLink(invite, format: format)
        } catch {
            log.error("Couldn't make an invite: \(error)")
            throw PeopleError(error)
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

    /// How a screen shows the maker of `invite`, given the store's contents: a contact already, a request either way,
    /// or a stranger, warned about when their name is like a contact's.
    func person(for invite: Invite, in snapshot: ContactStore.Snapshot) -> PersonSummary {
        let id = invite.publicIdentity.fingerprint
        let isBlocked = snapshot.blockedIDs.contains(id)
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
            invite.publicIdentity,
            profile: invite.profile,
            relationship: relationship,
            isBlocked: isBlocked,
            image: image(id),
            notice: LookalikeCheck(contacts: snapshot.contacts).notice(for: invite.profile.name, from: id)
        )
    }
}
