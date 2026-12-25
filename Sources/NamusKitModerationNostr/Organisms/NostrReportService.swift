import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// An operator's report desk over Nostr relays: the catalogue its pinned keys sign, and reports sent as NIP-56
/// reports (kind 1984), privately to the operator by default.
///
/// It's the Moderation kit's `ReportService` for an operator on Nostr, which a `ReportDesk` files through:
///
/// ```swift
/// let service = NostrReportService(
///     pool: pool, signer: signer, delivery: .privately(to: reportKey, relay: operatorRelay),
///     catalogue: catalogue, keys: keys, oneTimeKeys: keychain, log: log
/// )
/// ```
///
/// A report names its subject as Nostr does, through the app's ``PersonKeys``: a person by their key, an item by its
/// address, a message by its event ID and a photo or video by its SHA-256, each with its owner's key. A subject it
/// can't name so is refused. The reason's NIP-56 category is the one its catalogue entry gives under the extra
/// "nip56", such as `"extras": {"nip56": "spam"}`, and "other" when it gives none NIP-56 names. Each report is sent
/// as it was filed, dated when the person made it, and carries its identifier, so the operator takes a report filed
/// again, as after a lost answer, as the same report.
///
/// How it travels is its ``Delivery``:
///
/// - ``Delivery/privately(to:relay:)``, the recommended way: the report is a rumor sealed by the reporter's signer,
///   gift-wrapped (NIP-59) to the operator's report key, mined with the service's proof of work (NIP-13), and sent to
///   the operator's relay alone. The report key is the one the operator's signed catalogue announces, read with the
///   catalogue the report is checked against, so the operator can rotate it, and the key the app pinned while it
///   announces none. A report marked `isAnonymous`, as the desk marks one filed under an anonymous reason, or whose
///   reason is marked so, is sealed by a one-time key instead of the reporter's, one for each ticket, kept in the
///   secret store, so the operator can tell a report filed again from a new one but never who filed it. A report filed
///   anonymously, or a ticket sealed so once, stays so, whatever a later catalogue says, and while the keys can't be
///   read no report is sent. The report goes on the pool's connection to the operator's relay, so for anonymous
///   reports give it a pool whose relay doesn't log in with the person's key (NIP-42): the relay would know whose
///   connection sent it.
/// - ``Delivery/publicly``: the report is an event anyone can read, signed by the reporter, for other Nostr clients.
///   Everyone sees who reported whom, so it isn't the default. An anonymous report is signed by its one-time key here
///   too, and a report that carries a contact or evidence, which are for the operator alone, is refused rather than
///   published.
///
/// What the relays answer means what NamusKitNostr's `PublishVerdict` says, the one reading of an answer: accepted,
/// `duplicate:` among it, gives the ticket's update in `sent`. Relays that take no more for now, as the pool reads
/// their answers together, its `PublishResult.rateLimit`, give ``ModerationError/rateLimited(retryAfter:)``: a
/// `rate-limited:` answer with the wait it asks for, or a relay whose writes the pool has paused, as after such an
/// answer, with the time left on the pause. One that fails, doesn't answer or answers `error:` gives
/// ``ModerationError/unavailable``, as does a report that waits only for a relay the pool rests after it failed, so
/// the desk sends the report again later. A `pow:` answer the service's proof of
/// work can meet has the report made again once, mined to the work the relay asks for, and if that isn't taken either,
/// the desk tries again later; one asking for more work than the proof of work allows, and any other refusal, gives
/// ``ModerationError/refused``.
///
/// Its log, under "moderation-nostr.reports", holds the delivery, verdicts and error cases, never a report's words,
/// subject, number or keys. ``register(into:)`` adds the step that removes the one-time keys to the app's data wipe.
public struct NostrReportService: ReportService {
    /// How reports travel to the operator.
    public enum Delivery: Sendable, Hashable {
        /// Gift-wrapped to the operator's report key and sent to its relay alone: only the operator reads a report or
        /// learns who filed it. The recommended way.
        ///
        /// - Parameters:
        ///   - to: The report key the app pins, which a key the operator's catalogue announces takes the place of.
        ///   - relay: The operator's relay, the one relay reports are sent to.
        case privately(to: PublicKey, relay: URL)

        /// As events anyone can read, signed by the reporter, sent to every relay of the pool, for other Nostr
        /// clients: everyone sees who reported whom.
        case publicly
    }

    let pool: RelayPool
    let signer: any NostrSigner
    let delivery: Delivery
    let source: CatalogueSource
    let keys: PersonKeys
    let oneTimeKeys: OneTimeKeys
    let proofOfWork: ProofOfWork?
    let wrapping: GiftWrapping
    /// Mines an event with the work given, timed on the service's clock.
    let mine: @Sendable (ProofOfWork, UnsignedEvent) async -> UnsignedEvent
    /// Gift-wraps a rumor for a recipient, sealed by a signer, mining the wrap with the work given, timed on the
    /// service's clock and dated from now.
    let wrap: @Sendable (UnsignedEvent, PublicKey, any NostrSigner, ProofOfWork?) async throws(SignerError) -> Event
    let now: @Sendable () -> Date
    let log: Log

    /// Creates the service.
    ///
    /// - Parameters:
    ///   - pool: The relays reports go out on: the operator's alone when they go privately, every one when publicly.
    ///   - signer: The reporter's signer, which seals or signs each report a reason doesn't keep anonymous.
    ///   - delivery: How reports travel.
    ///   - catalogue: The operator's catalogue, whose reasons say how each report is sent, and whose signed copy may
    ///     announce the report key.
    ///   - keys: The keys of the app's people, by which reports name them.
    ///   - oneTimeKeys: Where the one-time keys of anonymous reports are kept, one for each ticket: a secret store,
    ///     such as the keychain.
    ///   - proofOfWork: The work done on each private report, and the most done on any report when a relay asks for
    ///     more; 8 bits in 2 seconds by default, or nil for none.
    ///   - wrapping: How private reports are gift-wrapped.
    ///   - clock: The clock mining is timed on.
    ///   - now: The date, which updates and gift wraps are dated from.
    ///   - log: Where the service logs, under "moderation-nostr.reports".
    public init(
        pool: RelayPool,
        signer: any NostrSigner,
        delivery: Delivery,
        catalogue: CatalogueSource,
        keys: PersonKeys,
        oneTimeKeys: any SecretStore,
        proofOfWork: ProofOfWork? = ProofOfWork(),
        wrapping: GiftWrapping = GiftWrapping(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.pool = pool
        self.signer = signer
        self.delivery = delivery
        source = catalogue
        self.keys = keys
        self.oneTimeKeys = OneTimeKeys(store: oneTimeKeys)
        self.proofOfWork = proofOfWork
        self.wrapping = wrapping
        mine = { work, event in await work.mine(event, clock: clock) }
        wrap = { (rumor, recipient, sealer, work) async throws(SignerError) -> Event in
            try await wrapping.wrap(rumor, for: recipient, sealedBy: sealer, at: now(), mining: work, clock: clock)
        }
        self.now = now
        var log = log
        log.category = "moderation-nostr.reports"
        self.log = log
    }

    /// The operator's catalogue, as the catalogue source loads it: the newest valid signed copy, else the one kept,
    /// else the app's own.
    public func catalogue() async throws(ModerationError) -> ReportCatalogue {
        await source.load()
    }

    /// Sends `report` to the operator as its ``Delivery`` says, and gives its ticket's update in `sent` once the relays
    /// it needs hold it.
    ///
    /// - Throws: ``ModerationError/unknownReason`` for a reason the catalogue doesn't hold now;
    ///   ``ModerationError/refused`` for a subject no report can name on Nostr, an anonymous report with a contact, a
    ///   public one with a contact or evidence, a signer that won't sign, or a relay that won't take it;
    ///   ``ModerationError/rateLimited(retryAfter:)`` and ``ModerationError/unavailable`` for a report to send again
    ///   later; ``ModerationError/storeFailed`` when the one-time keys of anonymous reports can't be read or kept, as
    ///   before the device's first unlock, so the report waits rather than go under the reporter's key.
    public func file(_ report: Report) async throws(ModerationError) -> ReportTicket.Update {
        let (catalogue, announcedKey) = await source.loadWithReportKey()
        guard let reason = catalogue.reasons.first(where: { $0.id == report.reasonID }) else {
            log.warning("A report's reason isn't in the operator's catalogue: refused")
            throw .unknownReason
        }
        let event: ReportEvent
        do throws(ModerationError) {
            event = try report.reportEvent(category: Self.category(of: reason), keys: keys)
        } catch {
            log.warning("Couldn't name a report's subject on Nostr: refused")
            throw error
        }
        // A report filed anonymously stays so, though the catalogue no longer keeps its reason anonymous.
        let isAnonymous = report.isAnonymous || reason.isAnonymous
        guard isAnonymous == false || report.answers.contact == nil else {
            log.warning("An anonymous report carries a contact: refused")
            throw .refused
        }
        try await deliver(event, of: report, isAnonymous: isAnonymous, announcedKey: announcedKey)
        return ReportTicket.Update(number: ReportTicket.Number(report.id), state: .sent, date: now())
    }

    /// Appeals travel with the operator's updates on tickets, whose way to the device over Nostr waits for the app's
    /// direct messages; until it comes, this throws.
    ///
    /// - Throws: ``ModerationError/unavailable``, always.
    public func appeal(_ number: ReportTicket.Number, statement: String) async throws(ModerationError) {
        log.notice("Asked to appeal over Nostr, which takes no appeals yet: unavailable")
        throw .unavailable
    }

    /// Adds the service's step to a data wipe, under the ID "moderation-nostr.reports": it removes the one-time keys
    /// of anonymous reports, so nothing on the device ties the person to a report they filed anonymously. A report
    /// filed anonymously after the wipe is sealed by a new key.
    ///
    /// When the secret store can't remove them, as before the device's first unlock, the step throws, so the wipe
    /// stays pending and runs it again.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public func register(into registry: inout Registry) {
        let oneTimeKeys = oneTimeKeys
        let log = log
        registry.add(DataWipe.Step("moderation-nostr.reports") {
            do {
                try await oneTimeKeys.removeAll()
            } catch {
                log.error("Couldn't remove the one-time keys of anonymous reports, for a data wipe: \(error)")
                throw error
            }
            log.info("Removed the one-time keys of anonymous reports, for a data wipe")
        })
    }

    /// The NIP-56 category `reason` is sent under: the one its "nip56" extra names, else "other".
    static func category(of reason: ReportCatalogue.Reason) -> ReportEvent.Category {
        reason.extras[categoryExtra].flatMap(ReportEvent.Category.init(rawValue:)) ?? .other
    }

    /// The extra of a catalogue's reason that names its NIP-56 category.
    static let categoryExtra = "nip56"
}
