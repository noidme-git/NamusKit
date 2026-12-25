import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitSync
import Synchronization

/// NamusKitPlaces' `AreaPostService` over Nostr relays, for any feed of posts tied to a place: it reads through any
/// NamusKitNostr `RelayService`, and publishes through a `RelayPoolTransport`, which signs each post and each deletion
/// when it sends it and sends the same event again until the relays have it.
///
/// ```swift
/// let service = NostrAreaPostService(
///     mapping: AreaEventMapping(codec: NoticeCodec()),
///     relays: pool,
///     signing: .single(signer),
///     store: files,
///     configuration: .init(relays: [ownRelay], mirrors: [otherRelay]),
///     log: log
/// )
/// let publication = try await service.publish(draft, key: AreaPost<Notice>.WriteKey())
/// ```
///
/// It keeps the area post service's contract, as NamusKitPlaces writes it:
///
/// - **The author is the signer** that ``AreaSigning`` gives for the post's scope.
/// - **Publishing** writes the event through the feed's ``AreaEventMapping``, and the transport signs it when it sends
///   it, to the configured relays, any one of which taking it is enough. The relays' answers mean what NamusKitNostr's
///   `RelayReason` table says: a post the relays have is posted; one a relay holds for review is held; a quota rule
///   (`[quota.…]`) is ``AreaPostError/limitReached``; a rule that names a field (`[rule@field]`), or an `invalid:`
///   answer, is ``AreaPostError/invalid(field:)``; `auth-required:` is ``AreaPostError/unauthorized``; a wait the relay
///   asks for is ``AreaPostError/rateLimited(retryAfter:)``, and so is a write the pool holds back while it pauses
///   writes to the relays, with the time left on the pause; no answer, `error:`, or a write that waits only for a relay
///   the pool rests is ``AreaPostError/unavailable``; and any other refusal is ``AreaPostError/refused``.
/// - **Mirrors.** Once the relays have a post, it's copied to the configured mirrors, such as public relays, so people
///   who read there find it. A mirror's answer never decides a publish: one that refuses or doesn't answer is logged
///   and left. A post held for review isn't copied, then or later, as nothing tells the service when the relay
///   approves it: a replaceable post's next version, published once it's approved, is copied, and a stored post never
///   is.
/// - **Where each post went** is kept in the file store, by its ID or address: the relays that took it, mirrors among
///   them. Withdrawing sends a deletion (NIP-09), with an `e` tag for each ID, an `a` for each address and a `k` for
///   each kind, never a deletion's, to every configured relay and every relay recorded for the posts, or every mirror
///   for a post with no record; through the transport as posts go: mined when a relay asks for proof of work, and the
///   same deletion sent again when a withdrawal is tried again before the configured relays have it. A relay that
///   answers it for good is no longer recorded. While a relay that took a post may take its deletion when it's sent
///   again, as when the relay service pauses writes to it or rests it, or it fails, the withdrawal throws
///   ``AreaPostError/copiesPending``, whatever the wait: the configured relays have it, so what follows a withdrawal
///   can go ahead, and the record keeps the deletion, which the same withdrawal sent again sends to the relays still to
///   take it alone. A recorded relay the `RelayService` no longer holds is sent a deletion that names it, through a
///   relay the relay service makes for it, as a `RelayPool` given a `makeRelay` does: a new one names the relays
///   recorded when the configuration names its ``Configuration/relays``, a kept one those still to take it. Else it
///   isn't, and stays recorded until a withdrawal reaches it.
/// - **Dates.** The transport dates each event as it makes it, and a replaceable post's writes in the order made, as
///   NamusKitPlaces' contract says: a new version after the last version or withdrawal at its address, a second on
///   when the clock hasn't moved that far, and a withdrawal no earlier than the last version, each as it went out,
///   mined or not, since mining for a relay moves an event's date on by the time it takes. So relays keep an edit
///   made in the second of the version it changes, though of two versions with one date they keep the lower event ID.
/// - **A write is answered once for its key** while the service runs. One that throws leaves its key without an
///   answer: sent again, it sends the same event, which a relay that has it answers as a duplicate, so trying again
///   after a lost answer, a relaunch among them, never posts twice, and a withdrawal sent again never reaches a version
///   published since. The answers themselves are kept in memory only: a key answered before a relaunch and sent again
///   after it is written again, so a stored post is posted twice.
/// - **Reads keep to the cover and the query**, read back checked: a post the cover doesn't hold, the codec refuses
///   or that has expired is never served. An ephemeral post is never stored, and withdrawing one throws
///   ``AreaPostError/unsupported``.
///
/// It writes under the category "places-nostr.posts", and the transport that sends its posts under "nostr.transport",
/// by counts and codes: never a post's body, cells, topics, labels, author or keys, nor a relay's words. Write keys and
/// post IDs are redacted.
public actor NostrAreaPostService<Codec: AreaEventCodec>: AreaPostService {
    /// The feed's own content.
    public typealias Body = Codec.Body

    /// Where the service publishes and reads, and how.
    public struct Configuration: Sendable, Hashable {
        /// The relays posts are published to and read from; nil, the default, for every relay of the service given.
        public var relays: Set<URL>?
        /// Relays of the service given that each post is copied to once the relays have it, such as public relays;
        /// none by default. Name them only beside ``relays``: their answers never decide a publish, and a post's
        /// withdrawal throws ``AreaPostError/copiesPending``, to be sent again, while one that took the post may take
        /// its deletion later.
        public var mirrors: Set<URL>
        /// The most posts a page holds, from 1 to 380; 100 by default.
        public var pageSize: Int
        /// The most values the relays take in one filter, across its kinds, authors and tags; by default the
        /// conservative limit NamusKitNostr assumes of a relay that publishes none. Set it from the relays' published
        /// limits.
        public var maximumValuesPerFilter: Int
        /// The answer that means a relay holds a post back, as for review; none by default.
        public var heldAnswer: RelayReason.Pattern?
        /// The most proof of work (NIP-13) a post or a deletion is mined to when a relay asks for it; none by default.
        public var proofOfWork: ProofOfWork?

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - relays: The relays posts are published to and read from; every relay of the service by default.
        ///   - mirrors: The relays each post is copied to once the relays have it; none by default.
        ///   - pageSize: The most posts a page holds; 100 by default.
        ///   - maximumValuesPerFilter: The most values the relays take in one filter; the conservative 50 by default.
        ///   - heldAnswer: The answer that means a relay holds a post back; none by default.
        ///   - proofOfWork: The most proof of work a post or a deletion is mined to when a relay asks; none by default.
        public init(
            relays: Set<URL>? = nil,
            mirrors: Set<URL> = [],
            pageSize: Int = 100,
            maximumValuesPerFilter: Int = RelayLimits.conservative.maxValuesPerFilter,
            heldAnswer: RelayReason.Pattern? = nil,
            proofOfWork: ProofOfWork? = nil
        ) {
            self.relays = relays
            self.mirrors = mirrors
            self.pageSize = pageSize
            self.maximumValuesPerFilter = maximumValuesPerFilter
            self.heldAnswer = heldAnswer
            self.proofOfWork = proofOfWork
        }
    }

    let mapping: AreaEventMapping<Codec>
    let relays: any RelayService
    let signing: AreaSigning
    let configuration: Configuration
    let now: @Sendable () -> Date
    let log: Log
    /// Sends each post's event, made and signed when it's sent, until the relays have it.
    let transport: RelayPoolTransport
    /// Where each post went.
    let ledger: RelayLedger
    /// The events the transport made in this run, for the posts they carry.
    let made: MadeEvents
    /// The deletions the transport is sending now: who signs each and the plan it goes under.
    let deletions: SendingDeletions
    /// The outbox destination the posts' items name, which keys the events the transport keeps.
    let destination: String
    /// The publishes and withdrawals answered, and those being sent now, under their keys.
    var writes = Writes()
    /// The IDs of the ephemeral posts published, which no relay stores.
    var ephemeralIDs: Set<AreaPost<Body>.ID> = []

    /// Creates the service of a feed.
    ///
    /// - Parameters:
    ///   - mapping: How the feed's posts are written as events and read back.
    ///   - relays: Where posts are published and read: an app's `RelayPool`, or an `InMemoryRelay` in tests and
    ///     previews.
    ///   - signing: Who signs the posts: the author of each.
    ///   - store: Where the events being sent and the relays each post went to are kept, so both outlast a relaunch.
    ///     It holds signed events, relays' URLs and, under signing for each cell, the cells posts were signed for:
    ///     protect its files as the app's own.
    ///   - directory: The directory of `store` the service keeps them in, one for each feed; "area-posts" by default.
    ///   - configuration: Where it publishes and reads, and how.
    ///   - clock: The clock mining is timed on, when a relay asks for proof of work.
    ///   - now: The date posts are made, sent and checked for expiry at.
    ///   - log: Where it writes, under the category "places-nostr.posts", and its transport under "nostr.transport".
    /// - Precondition: `directory` isn't empty, and mirrors are named only beside the configuration's relays.
    public init(
        mapping: AreaEventMapping<Codec>,
        relays: any RelayService,
        signing: AreaSigning,
        store: some FileStore,
        directory: String = "area-posts",
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(!directory.isEmpty, "An area post service keeps its files in a directory of its own.")
        precondition(
            configuration.relays != nil || configuration.mirrors.isEmpty,
            "Mirrors are named beside the relays a post is published to."
        )
        var log = log
        log.category = "places-nostr.posts"
        let made = MadeEvents()
        let deletions = SendingDeletions(destination: "\(directory)/deletions")
        let plan = PublishPlan(
            relays: configuration.relays, proofOfWork: configuration.proofOfWork, heldAnswer: configuration.heldAnswer
        )
        self.mapping = mapping
        self.relays = relays
        self.signing = signing
        self.configuration = configuration
        self.now = now
        self.log = log
        self.made = made
        self.deletions = deletions
        destination = directory
        ledger = RelayLedger(store: store, directory: "\(directory)/relays")
        transport = RelayPoolTransport(
            relays: relays,
            store: store,
            directory: "\(directory)/sending",
            plan: { item in deletions.deletion(for: item)?.plan ?? plan },
            now: now,
            log: log,
            makeEvent: Self.makeEvent(
                signing: signing, maximumScopeLength: mapping.maximumScopeLength, clock: clock, keepingIn: made,
                deletions: deletions
            )
        )
    }

    /// How the transport makes an item's event when it sends it: the event its item says, dated for a write made at
    /// `date` and mined to the work a relay asked for by the `AddressDates` it keeps, and signed: a post by the signer
    /// for its scope, and kept in `made` for the publish that sent it; a deletion by the signer `deletions` has for it,
    /// and kept there for the withdrawal that sent it.
    private static func makeEvent(
        signing: AreaSigning,
        maximumScopeLength: Int,
        clock: some Clock<Duration>,
        keepingIn made: MadeEvents,
        deletions: SendingDeletions
    ) -> RelayPoolTransport.MakeEvent {
        let dates = AddressDates()
        return { item, date, work in
            let draft = try UnsignedEvent(parsing: item.payload)
            let deletion = deletions.deletion(for: item)
            let signer: any NostrSigner
            if let deletion {
                signer = deletion.signer
            } else if let scope = AreaTags.scope(in: draft.tags, maximumLength: maximumScopeLength) {
                signer = try await signing.signer(for: scope)
            } else {
                throw AreaPostError.malformed
            }
            let event = await dates.event(for: draft, madeAt: date, minedTo: work, on: clock)
            let signed = try await event.signed(by: signer)
            (deletion == nil ? made : deletions.made).keep(signed, for: item.id)
            return signed
        }
    }

    // MARK: Publishing

    /// Publishes `draft`, signed by the signer for its scope when the transport sends it, to the configured relays,
    /// then copies it to the mirrors; once for `key`. Sent again with `key` while the first is being sent, it waits
    /// for that one's answer. A publish runs to its answer even when the task that asked for it is cancelled, so no
    /// write is left half-sent.
    ///
    /// - Returns: The post as published, or as held for review.
    /// - Throws: What the mapping throws for the draft, ``AreaPostError/unauthorized`` when the signer says no or its
    ///   key is no one the app's `PersonKeys` knows, ``AreaPostError/malformed`` when the signer's answer can't be
    ///   trusted, and what the relays' answers mean, as the type's documentation says. Once the relays have the post,
    ///   it's answered, whatever happens after.
    public func publish(
        _ draft: AreaPost<Body>.Draft,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Body>.Publication {
        try await once(key, in: \.publishes) { try await self.send(draft, key: key) }
    }

    /// Publishes `draft` as ``publish(_:key:)`` says, for its first call with `key`.
    private func send(
        _ draft: AreaPost<Body>.Draft,
        key: AreaPost<Body>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Body>.Publication {
        let signer = try await signer(for: draft.scope)
        guard let author = mapping.people.person(for: signer.publicKey) else {
            log.error("The signer's key is no one the app knows, so write \(redacted: key.rawValue) isn't posted")
            throw .unauthorized
        }
        let unsigned: UnsignedEvent
        do throws(AreaPostError) {
            unsigned = try mapping.event(for: draft, author: signer.publicKey, createdAt: now())
        } catch {
            log.warning("Write \(redacted: key.rawValue) isn't a post the feed takes: \(error)")
            throw error
        }
        let item = Outbox.Item(id: key.rawValue, destination: destination, event: unsigned, priority: .high)
        let result: PublishResult
        do {
            result = try await transport.publish(item)
        } catch {
            let failure = AreaPostError(failure: error)
            log.warning("Write \(redacted: key.rawValue) wasn't sent: \(failure)")
            throw failure
        }
        if let failure = Self.error(of: result, held: configuration.heldAnswer) {
            log.warning("The relays didn't take write \(redacted: key.rawValue): \(public: result.verdict), \(failure)")
            throw failure
        }
        return await answer(to: result, for: draft, by: author, unsigned: unsigned, item: item)
    }

    /// The answer to a publish the relays took, with the post as it was sent, by `author`, the person the write began
    /// for: read back from its event, or made from the draft when the event can't be read back; recorded, and copied to
    /// the mirrors when it isn't held. It never throws: the relays have the post, so its key gets this answer.
    private func answer(
        to result: PublishResult,
        for draft: AreaPost<Body>.Draft,
        by author: PersonID,
        unsigned: UnsignedEvent,
        item: Outbox.Item
    ) async -> AreaPost<Body>.Publication {
        var event = made.take(item.id, matching: result.eventID)
        let isHeld = if case .held = result.verdict { true } else { false }
        if event == nil, !isHeld {
            // The transport sent the event it kept from an earlier run: the relays serve it.
            event = try? await storedEvents([Filter(ids: [result.eventID])]).first
        }
        let post = event.flatMap(mapping.post(from:))
            ?? Self.post(draft, id: result.eventID, unsigned: unsigned, author: author)
        var holders = Self.holders(of: result.outcomes, held: configuration.heldAnswer)
        var took = Self.accepting(result.outcomes)
        if !isHeld, let event, !configuration.mirrors.isEmpty {
            let copied = await mirror(event)
            holders.formUnion(Self.holders(of: copied, held: nil))
            took.formUnion(Self.accepting(copied))
        }
        if draft.persistence == .ephemeral {
            ephemeralIDs.insert(post.id)
        } else {
            record(holders, took: took, of: post, kind: unsigned.kind, cell: signing.cell(for: draft.scope))
        }
        log.info("Posted \(redacted: post.id.rawValue)\(public: isHeld ? ", held for review" : "")")
        return isHeld ? .held(post) : .posted(post)
    }

    /// Copies `event` to the mirrors, and gives their answers.
    private func mirror(_ event: Event) async -> [URL: PublishOutcome] {
        let mirrors = configuration.mirrors
        let result = await relays.publish(event, plan: PublishPlan(relays: mirrors, priority: .low))
        let outcomes = result.outcomes.filter { mirrors.contains($0.key) }
        let holders = Self.holders(of: outcomes, held: nil)
        log.info("\(holders.count) of \(mirrors.count) mirror(s) took post \(redacted: event.id.hexEncodedString())")
        return outcomes
    }

    // MARK: Signing

    /// The signer for a post filed under `scope`.
    func signer(for scope: AreaScope) async throws(AreaPostError) -> any NostrSigner {
        do throws(SignerError) {
            return try await signing.signer(for: scope)
        } catch {
            let failure = AreaPostError(failure: error)
            log.warning("No signer for the post: \(failure)")
            throw failure
        }
    }
}

/// The events a transport made in this run, by the item they carry, so the service that sent an item gets the event
/// the relays took. A lock-guarded box rather than the service's own state, as the transport's `makeEvent` fills it
/// off the service's actor.
final class MadeEvents: Sendable {
    private let events = Mutex<[String: Event]>([:])

    /// Keeps `event` as the one made for the item `id`, in place of one made before.
    func keep(_ event: Event, for id: String) {
        events.withLock { $0[id] = event }
    }

    /// The event made for the item `id`, when it's the event `eventID`, which it then forgets; nil when it isn't, and
    /// the event made, if any, is kept for the item's next try.
    func take(_ id: String, matching eventID: Event.ID) -> Event? {
        events.withLock { events in
            guard events[id]?.id == eventID else { return nil }
            return events.removeValue(forKey: id)
        }
    }
}

/// The deletions a transport is sending now, by their items: who signs each and the plan it goes under, which the
/// transport asks for as it makes and sends a deletion, and the deletions it made. A lock-guarded box like the events
/// made, since the transport asks off the service's actor.
final class SendingDeletions: Sendable {
    /// What the transport needs of one deletion.
    struct Deletion: Sendable {
        /// The key that signed the posts, which signs their deletion.
        let signer: any NostrSigner
        /// The relays the deletion goes to, and which of them must take it.
        let plan: PublishPlan
    }

    /// The outbox destination the deletions' items name, which keeps the events the transport keeps for them apart
    /// from the posts'.
    let destination: String
    /// The deletions the transport made in this run, for the withdrawals that sent them.
    let made = MadeEvents()
    private let deletions = Mutex<[String: Deletion]>([:])

    init(destination: String) {
        self.destination = destination
    }

    /// What the transport needs of the deletion `item` carries while it's sent; nil for a post's item.
    func deletion(for item: Outbox.Item) -> Deletion? {
        guard item.destination == destination else { return nil }
        return deletions.withLock { $0[item.id] }
    }

    /// Keeps `deletion` for the item `id` while it's sent.
    func begin(_ deletion: Deletion, for id: String) {
        deletions.withLock { $0[id] = deletion }
    }

    /// Forgets the deletion of the item `id`, once it's sent.
    func end(_ id: String) {
        deletions.withLock { $0[id] = nil }
    }
}
