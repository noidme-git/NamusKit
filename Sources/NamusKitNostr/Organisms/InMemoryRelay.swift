import Foundation
import NamusKitRealtime

/// A relay kept in memory, for tests and previews: a ``RelayService`` that keeps events as relays do, answers each
/// publish as they do, and serves subscriptions, with no network and on the date its `now` gives.
///
/// ```swift
/// let clock = ManualClock()
/// let relay = InMemoryRelay(url: URL(string: "wss://relay.example.com")!, now: { clock.date })
/// let notes = Notes(relays: relay)       // code that takes any RelayService
///
/// await notes.post(note)
/// #expect(await relay.storedEvents == [note])
/// ```
///
/// What it keeps:
/// - **Versions (NIP-01).** Of a replaceable kind, only each author's newest; of an addressable kind, only the newest
///   at each ``Event/Address``; of two versions of one date, the one with the lower ID. An older version that comes
///   later is refused with `replaced: have newer event`. An ephemeral event isn't kept: it goes to the subscriptions
///   open as it comes.
/// - **Deletions (NIP-09).** Only the author's own events go: by ID, and by address the versions dated up to the
///   deletion. What went is refused when it comes again, with `deleted: user requested deletion`, while a newer version
///   is taken. A deletion that names no event and no address, or names a deletion, is refused as `invalid:`; so, by
///   default, is one that names no kind or another author's address, the checks its ``DeletionRules`` may leave off.
/// - **Expiry (NIP-40).** An event that has expired as it comes is refused with `invalid: event expired`, one it keeps
///   already too. One that expires once it's kept stays kept, as a relay may keep it until it deletes it in its own
///   time, and this one never deletes it: it's in ``storedEvents``, and keeps out an older version of its thing,
///   refused with `replaced: have newer event`. From its ``Event/expirationDate`` on, a subscription and a fetch leave
///   it out, as a pool's relays drop it (``Relay/Configuration/dropsExpiredEvents``).
///
/// How it answers: it checks each event's ID and signature, refusing one that isn't authentic with
/// `invalid: bad signature` or `invalid: id mismatch`, and answers `duplicate: have this event` with an acceptance for
/// an unexpired event it holds already, in the words relays commonly use. Its policy refuses an event with the reason
/// it gives, such as `restricted: held for review`, which a plan's ``PublishPlan/heldAnswer`` reads as held. The
/// answers mean what ``RelayReason/meaning(held:)`` says, so a publish gives the verdict a ``RelayPool`` would give for
/// them. It plays the relay, not the pool's checks before sending: it publishes no limits, so it's sent what a pool
/// would keep back, and answers that as a relay does; and a `pow:` reason from its policy reads as from a relay that
/// publishes no difficulty, a remake for the whole of the plan's ``PublishPlan/proofOfWork``.
///
/// A subscription gets the stored events that match, newest first and of one date the lower ID first, each filter's
/// ``Filter/limit`` taking its newest, up to the relay's cap on a limit, but those that have expired; then
/// ``SubscriptionUpdate/endOfStoredEvents``; then each new event that matches, as it's taken. With a ``ReadCursor``, it
/// serves the stored events since the cursor's place, and moves the cursor on to the newest of them, an expired one
/// too, as a ``Relay`` does at their end. A fetch reads the stored events in pages, as a ``RelayPool`` reads them from
/// a relay with that cap, and leaves out those that have expired once each page is cut. Like a pool's relay that
/// doesn't list NIP-50, it leaves out each filter with a ``Filter/search``: for filters that all search, a subscription
/// gets only the end of the stored events, and ends, and a fetch throws ``NostrError/noRelayAnswered``; a fetch with
/// some that search reads the others to one page, with no cursor, as a pool's fetch with a search does. While the relay
/// is unreachable (``setReachable(_:)``) it takes nothing, a subscription gets no stored events, only their end, a
/// fetch throws that too, and ``connectedRelays()`` is empty, so a reader can tell that nobody answered.
///
/// It logs nothing: it stands in for a relay, whose answers the code under test logs.
public actor InMemoryRelay: RelayService {
    /// The relay's URL, which its answers and its subscriptions' events carry.
    public nonisolated let url: URL

    /// Every event sent to it while reachable, in order, whether it took it or not.
    public private(set) var receivedEvents: [Event] = []

    private let now: @Sendable () -> Date
    /// What it sends of its stored events: at most `maximumLimit` for a filter, with a limit or without.
    private let limits: RelayLimits
    /// The operator's checks on deletions, beyond those every relay keeps.
    private let deletionRules: DeletionRules
    private var policy: @Sendable (Event) -> RelayReason?
    private var isReachable = true
    /// The events it keeps, by ID.
    private var kept: [Event.ID: Event] = [:]
    /// The events their authors deleted by ID (NIP-09): each is refused when it comes again.
    private var deletedIDs: Set<AuthoredID> = []
    /// For each address its author deleted, the latest deletion's date: the versions dated up to it are refused.
    private var deletedAddresses: [Event.Address: Date] = [:]
    /// The open subscriptions, by ID.
    private var subscriptions: [String: OpenSubscription] = [:]
    /// The last token given to a subscription; tokens are never reused.
    private var lastToken: UInt64 = 0

    /// Creates an empty relay, reachable, that takes every authentic event its policy lets through.
    ///
    /// - Parameters:
    ///   - url: The relay's URL.
    ///   - now: The relay's date, which an event's date and expiry are judged against.
    ///   - maximumLimit: The most stored events one filter gets, its newest, as a relay caps a filter's
    ///     ``Filter/limit``: a filter with a higher limit, or none, gets this many. By default the cap a client assumes
    ///     of a relay that publishes none, ``RelayLimits/conservative``'s ``RelayLimits/maxLimit``, 500.
    ///   - deletionRules: The checks the relay's operator puts on deletions; each on by default.
    ///   - policy: Why the relay refuses an event, such as `RelayReason("restricted: held for review")`, or `nil` to
    ///     take it; it takes every event by default.
    public init(
        url: URL,
        now: @escaping @Sendable () -> Date = { Date() },
        maximumLimit: Int = RelayLimits.conservative.maxLimit,
        deletionRules: DeletionRules = DeletionRules(),
        policy: @escaping @Sendable (Event) -> RelayReason? = { _ in nil }
    ) {
        self.url = url
        self.now = now
        var limits = RelayLimits.conservative
        limits.maxLimit = maximumLimit
        limits.defaultLimit = maximumLimit
        self.limits = limits
        self.deletionRules = deletionRules
        self.policy = policy
    }

    /// The events it keeps now, newest first, and of one date the lower ID first: those that have expired too, as it
    /// never deletes one.
    public var storedEvents: [Event] {
        Self.ordered(kept.values)
    }

    /// Makes the relay reachable or not. Unreachable, it takes nothing, and a subscription gets only the end of the
    /// stored events, then the new ones once it's reachable again.
    public func setReachable(_ isReachable: Bool) {
        self.isReachable = isReachable
    }

    /// Replaces the relay's policy: why it refuses an event, or `nil` to take it.
    public func setPolicy(_ policy: @escaping @Sendable (Event) -> RelayReason?) {
        self.policy = policy
    }

    // MARK: RelayService

    /// Publishes `event` to the relay, as `plan` says, and returns its answer with the plan's verdict on it, and
    /// whether that's a rate limit, as a pool reads it: a `rate-limited:` answer is one, with the wait it asks for.
    ///
    /// The relay is sent the event when the plan's ``PublishPlan/relays`` name it, or are every relay, and no relay
    /// but this one must accept it; otherwise it's sent nothing, and the verdict is a retry, as for a pool without
    /// the relays the plan needs.
    public func publish(_ event: Event, plan: PublishPlan) -> PublishResult {
        let needed = plan.acceptance.relays
        guard (plan.relays?.contains(url) ?? true) || needed.contains(url), needed.isSubset(of: [url]) else {
            return PublishResult(eventID: event.id, outcomes: [:], verdict: .retry(after: nil))
        }
        let outcome = receive(event)
        let moreWork = plan.bitsToMine(asked: nil, credit: ProofOfWork.credit(of: event))
        let verdict = PublishVerdict(outcome, held: plan.heldAnswer, moreWork: moreWork)
        let signal = PublishResult.RateLimit.Signal(outcome, held: plan.heldAnswer)
        let rateLimit = PublishResult.RateLimit(verdict: verdict, signals: [signal], everyOneNeeded: false)
        return PublishResult(eventID: event.id, outcomes: [url: outcome], verdict: verdict, rateLimit: rateLimit)
    }

    /// Subscribes to the stored and new events that match any of `filters` but those that search, leaving out the
    /// stored events that have expired. On relays that don't include this one, or when every filter searches, it gets
    /// only the end of the stored events, and ends.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on; every relay, this one, by default.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default. A new subscription with the ID
    ///     of an open one ends that one.
    ///   - cursor: Where to read on from, and to keep how far reading gets; none by default. It moves on once the
    ///     stored events are served, while the relay is reachable.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(
        to filters: [Filter],
        on urls: Set<URL>? = nil,
        id: String? = nil,
        resume cursor: ReadCursor? = nil
    ) throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        try SubscriptionID.validate(id)
        subscriptions.removeValue(forKey: id)?.continuation.finish()
        lastToken += 1
        let (updates, continuation) = AsyncStream.makeStream(of: SubscriptionUpdate.self)
        let subscription = Subscription(id: id, token: lastToken, updates: updates)
        guard urls?.contains(url) ?? true, let read = RelayPool.filters(filters, readBy: false) else {
            continuation.yield(.endOfStoredEvents)
            continuation.finish()
            return subscription
        }
        let date = now()
        let filters = cursor?.resumed(read, on: url, now: date) ?? read
        if isReachable {
            var reading = cursor.map { CursorReading($0, relay: url, filters: filters) }
            for event in storedMatches(of: filters) {
                reading?.note(event)
                guard !event.isExpired(at: date) else { continue }
                continuation.yield(.event(event, relay: url))
            }
            _ = reading?.end(at: date, within: limits)
        }
        continuation.yield(.endOfStoredEvents)
        subscriptions[id] = OpenSubscription(token: lastToken, filters: filters, continuation: continuation)
        return subscription
    }

    /// Ends a subscription. Does nothing for one already ended, or replaced by a newer one with the same ID.
    public func unsubscribe(_ subscription: Subscription) {
        guard subscriptions[subscription.id]?.token == subscription.token else { return }
        subscriptions.removeValue(forKey: subscription.id)?.continuation.finish()
    }

    /// The relay's URL while it's reachable, and none while it isn't.
    public func connectedRelays() -> Set<URL> {
        isReachable ? [url] : []
    }

    /// Reads one page of the stored events that match any of `filters`, newest first, from where the page `cursor`
    /// came with stopped, as a ``RelayPool`` reads them from a relay with this one's cap on a limit: it pages by every
    /// event it keeps, and only then leaves out those that have expired.
    ///
    /// - Parameters:
    ///   - filters: Which events to read: those matching any of them, within their `since` and `until`. Their own
    ///     `limit` gives way to the page's.
    ///   - urls: The relays to read; every relay, this one, by default.
    ///   - pageSize: The most events a page holds, from 1 to 380, others taken to the nearer; 200 by default.
    ///   - cursor: Where the page starts: the ``FetchPage/next`` of the page before, or `nil` for the newest.
    /// - Throws: ``NostrError/invalidCursor`` for a cursor a fetch of other events gave, or given with a search, and
    ///   ``NostrError/noRelayAnswered`` while the relay is unreachable, when `urls` doesn't include it, or when every
    ///   filter searches.
    public func fetch(
        _ filters: [Filter],
        on urls: Set<URL>? = nil,
        pageSize: Int = 200,
        after cursor: FetchCursor? = nil
    ) throws(NostrError) -> FetchPage {
        var pager = try FetchPager(filters, pageSize: pageSize, after: cursor)
        guard isReachable, urls?.contains(url) ?? true else { throw .noRelayAnswered }
        let date = now()
        while true {
            guard let window = RelayPool.filters(pager.window, readBy: false) else { throw .noRelayAnswered }
            let answers = FilterPlan(window, limits: limits).requests.map { request in
                FetchAnswer(filters: request, events: storedMatches(of: request), dropsExpiredEvents: true)
            }
            if case .page(let page) = pager.read(answers, at: date) {
                return page
            }
        }
    }

    // MARK: Taking events

    /// The relay's answer to `event`, which it takes when it's authentic, new, unexpired, allowed and not deleted.
    private func receive(_ event: Event) -> PublishOutcome {
        guard isReachable else { return .failed(.connectionFailed(.cannotConnectToHost)) }
        receivedEvents.append(event)
        if let answer = answerWithoutTaking(event, at: now()) {
            return answer
        }
        if event.kind.isEphemeral {
            deliver(event)
            return .accepted(Answer.taken)
        }
        return keep(event)
    }

    /// The relay's answer to `event` when it doesn't take it as a new event at `date`, in the order relays commonly
    /// check: one that isn't authentic, one that has expired, one it holds already, one its policy refuses, a deletion
    /// it refuses, and one its author deleted; `nil` for any other. A relay checks the expiry as it reads the event,
    /// before it looks for the event among those it keeps, so an expired event it keeps is refused, not a duplicate.
    private func answerWithoutTaking(_ event: Event, at date: Date) -> PublishOutcome? {
        if let invalidity = Self.invalidity(of: event) {
            return .refused(invalidity)
        }
        if event.isExpired(at: date) {
            return .refused(Answer.expired)
        }
        if kept[event.id] != nil {
            return .accepted(Answer.duplicate)
        }
        if let refusal = policy(event) ?? deletionRefusal(of: event) {
            return .refused(refusal)
        }
        return isDeleted(event) ? .refused(Answer.deleted) : nil
    }

    /// Keeps `event` in place of an older version of its thing, refusing it when the version kept comes first, takes
    /// down what it deletes when it's a deletion, and sends it to the subscriptions it matches.
    private func keep(_ event: Event) -> PublishOutcome {
        if let address = event.address, let current = kept.values.first(where: { $0.address == address }) {
            guard Event.comesFirst(event, current) else { return .refused(Answer.replaced) }
            kept[current.id] = nil
        }
        if let targets = event.deletionTargets {
            takeDown(targets, deletedBy: event)
        }
        kept[event.id] = event
        deliver(event)
        return .accepted(Answer.taken)
    }

    // MARK: Deletions

    /// Why the relay refuses `event` as a deletion (NIP-09), or `nil` when it isn't one or the relay takes it. A
    /// deletion must name an event or an address, and may name no deletion, by its kind or its ID, since taking one
    /// down would bring back what it took down; the ``DeletionRules`` may ask too that it name a kind, and no other
    /// author's address.
    private func deletionRefusal(of event: Event) -> RelayReason? {
        guard event.kind == .deletion else { return nil }
        let ids = event.tags(named: "e").compactMap { tag in tag.value.flatMap { try? Event.ID(hexEncoded: $0) } }
        let addresses = event.tags(named: "a").compactMap { tag in tag.value.flatMap(Event.Address.init(tagValue:)) }
        let kinds = event.tags(named: "k").compactMap(\.value)
        if ids.isEmpty, addresses.isEmpty {
            return Answer.deletesNothing
        }
        if deletionRules.requiresKinds, kinds.isEmpty {
            return Answer.deletesNoKind
        }
        if kinds.contains(Event.Kind.deletion.description) || ids.contains(where: { kept[$0]?.kind == .deletion }) {
            return Answer.deletesADeletion
        }
        if deletionRules.refusesOtherAuthorsAddresses, addresses.contains(where: { $0.author != event.author }) {
            return Answer.deletesAnotherAuthors
        }
        return nil
    }

    /// Takes down what `deletion` names of its author's: the events by ID, and the versions at each address dated up
    /// to the deletion; and remembers both, to refuse them when they come again.
    private func takeDown(_ targets: (ids: Set<Event.ID>, addresses: Set<Event.Address>), deletedBy deletion: Event) {
        for id in targets.ids {
            deletedIDs.insert(AuthoredID(id: id, author: deletion.author))
            if kept[id]?.author == deletion.author {
                kept[id] = nil
            }
        }
        for address in targets.addresses {
            deletedAddresses[address] = max(deletedAddresses[address] ?? deletion.createdAt, deletion.createdAt)
            kept = kept.filter { $0.value.address != address || $0.value.createdAt > deletion.createdAt }
        }
    }

    /// Whether `event`'s author deleted it: by its ID, or by its address at its date or later.
    private func isDeleted(_ event: Event) -> Bool {
        if deletedIDs.contains(AuthoredID(id: event.id, author: event.author)) {
            return true
        }
        guard let address = event.address, let deletedUpTo = deletedAddresses[address] else { return false }
        return event.createdAt <= deletedUpTo
    }

    /// Why `event` isn't authentic, as relays commonly word it, or `nil` when it is: its ID must be its content's, and
    /// its signature its author's.
    private static func invalidity(of event: Event) -> RelayReason? {
        guard event.unsignedEvent.id == event.id else { return Answer.idMismatch }
        guard event.author.isValidSignature(event.signature, for: event.id.rawRepresentation) else {
            return Answer.badSignature
        }
        return nil
    }

    /// Sends `event` to every open subscription it matches, forgetting those no longer iterated.
    private func deliver(_ event: Event) {
        for (id, open) in subscriptions where open.filters.contains(where: { $0.matches(event) }) {
            if case .terminated = open.continuation.yield(.event(event, relay: url)) {
                subscriptions[id] = nil
            }
        }
    }

    // MARK: Reading

    /// The kept events that match any of `filters`, those that have expired too, as a relay that keeps them sends them:
    /// newest first, each filter's limit, at most the relay's, taking its newest.
    private func storedMatches(of filters: [Filter]) -> [Event] {
        let events = storedEvents
        var chosen = Set<Event.ID>()
        for filter in filters {
            let matches = events.lazy.filter(filter.matches).prefix(max(0, limits.mostStoredEvents(for: filter)))
            chosen.formUnion(matches.map(\.id))
        }
        return events.filter { chosen.contains($0.id) }
    }

    /// `events` newest first, and of one date the lower ID first (NIP-01).
    private static func ordered(_ events: some Sequence<Event>) -> [Event] {
        events.sorted(by: Event.comesFirst)
    }

    /// An event's ID with the author a deletion names it for: only that author's event of the ID goes.
    private struct AuthoredID: Hashable {
        let id: Event.ID
        let author: PublicKey
    }

    /// A subscription the relay sends new events to.
    private struct OpenSubscription {
        /// The token of the subscribe call that opened it.
        let token: UInt64
        let filters: [Filter]
        let continuation: AsyncStream<SubscriptionUpdate>.Continuation
    }
}
