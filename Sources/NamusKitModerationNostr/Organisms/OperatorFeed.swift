import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// The operator's labels (NIP-32, kind 1985) on what the app shows, and the deny list its removals make, followed in
/// one subscription on the app's relays.
///
/// The feed takes a label only when one of the operator's pinned keys signed it, in the operator's namespace, and only
/// for the values of its ``Vocabulary``: by default the coarse "removed", "held" and "warning", which never carry a
/// reason. Any other label is ignored, and counted in the log. What it follows:
///
/// - **Removals, always.** Every "removed" label joins ``denyList``, which hides copies the phone cached of what the
///   operator took down, whatever's on screen. The list and the date removals were read up to are kept in the file
///   `deny-list` in the feed's directory, a versioned file, so a relaunch keeps them and asks only for removals since.
///   Relays send at most a page of stored removals for a request, so the feed reads them in pages, newest first, and
///   that date moves only once the pages reach it, with no relay closing the subscription before its end. Removals
///   that come after are taken at once, and read again from that date as the feed next asks.
/// - **What's on screen.** ``follow(_:)`` names the subjects the app shows, and the feed asks for their labels by
///   address, event ID and person, in the same subscription. ``labels(for:)`` gives a subject's labels, and those on
///   where it sits, until the app follows other subjects.
///
/// Identifiers are read in Nostr's own spelling: an item's address as its `a` tag writes it, an event's ID in
/// lowercase hex, and a person as ``PersonKeys`` names them. A label names a person as its subject only when it names
/// no event or address beside them, so a removal of one thing never denies everything its owner made.
///
/// ```swift
/// let feed = OperatorFeed(
///     pool: pool, operators: [operatorKey], namespace: "example.moderation", keys: .npub, store: files
/// )
/// await feed.start()
/// await feed.follow(Set(visibleSubjects))
/// for await change in await feed.updates() { refresh(change) }
/// ```
///
/// When the relays close its subscription, or one of them closes it before they answered a request whole, the feed
/// asks again after a wait that grows with each try, until they answer a request whole. A relay that closes every
/// request, such as one that wants an authentication the app doesn't give or refuses the feed's filters, so keeps it
/// asking: it takes the other relays' new labels only as it asks, up to 5 minutes apart, and removals stay read up to
/// the same date. Keep such a relay out of the feed's pool. Its log, under
/// "moderation-nostr.feed", holds counts, the fallbacks taken and error cases, never an identifier, a key or a label.
/// ``issuers`` names the operators as its labels do, for a `VisibilityPolicy`, and ``register(into:)`` adds the step
/// that erases what it keeps to the app's data wipe.
public actor OperatorFeed {
    /// What changed in the feed.
    public enum Change: Sendable, Hashable {
        /// The labels on a followed subject, or on where one sits, changed: by its identifier.
        case labels(ContentID)
        /// The deny list changed, and the change is kept.
        case denyList
    }

    /// The label values a feed takes, and the one that denies what it's on.
    public struct Vocabulary: Sendable, Hashable {
        /// The values the feed takes; any other is ignored.
        public var values: Set<String>
        /// The value that puts what it's on in the deny list, taken whether or not ``values`` holds it.
        public var removal: String

        /// Creates a vocabulary.
        ///
        /// - Parameters:
        ///   - values: The values the feed takes; "removed", "held" and "warning" by default.
        ///   - removal: The value that denies; "removed" by default.
        public init(values: Set<String> = ["removed", "held", "warning"], removal: String = "removed") {
            self.values = values
            self.removal = removal
        }
    }

    /// The wait before asking again after the relays close the subscription: 5 seconds, growing to 5 minutes.
    private static let retry = Backoff(initialDelay: .seconds(5), maximumDelay: .seconds(300))

    let pool: RelayPool
    let operators: Set<PublicKey>
    let namespace: String
    let keys: PersonKeys
    let values: Set<String>
    let removal: String
    let store: any FileStore
    /// The feed's directory in the store, which holds its file.
    let directory: String
    let path: String
    private let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log

    /// What the feed keeps in its file.
    var kept: OperatorFeedArchive.Contents
    /// Whether the feed may write its file: not when it couldn't read it, or a newer version wrote it.
    var mayKeep: Bool
    /// Whether the date removals were read up to moved since the feed last kept it.
    var hasUnkeptCursor = false
    /// Whether the deny list changed since the feed last kept and announced it.
    var hasUnkeptDenial = false
    /// How far the feed has read the operator's removals, page by page, and how the relays are answering its request.
    var pages: RemovalPages

    var targets = LabelTargets([], keys: .npub)
    var labelsByID: [ContentID: [ContentLabel]] = [:]
    var isStarted = false
    /// Counts the feed's starts, follows and stops, so the requests and answers of an earlier one are ignored.
    private var generation = 0
    private var current: Subscription?
    private var reading: Task<Void, Never>?
    private var listeners: [Int: AsyncStream<Change>.Continuation] = [:]
    private var nextListener = 0
    var ignoredCount = 0
    var takenCount = 0

    /// Creates a feed of the operator's labels, which reads what it kept and waits for ``start()``.
    ///
    /// - Parameters:
    ///   - pool: The relays to follow the labels on.
    ///   - operators: The keys whose labels count, pinned by the app.
    ///   - namespace: The operator's namespace, as its configuration names it.
    ///   - keys: How people map to keys: the people labels name, and the operators as labels' issuers. A key it knows
    ///     no one by is named by its `npub`.
    ///   - vocabulary: The values the feed takes, and the one that denies; the coarse three by default.
    ///   - pageSize: How many removals a request asks for, at least 1; 250 by default. Keep it well under the smallest
    ///     limit any of the relays puts on a filter, as a relay that sends fewer than the feed asked for has sent all
    ///     it has; a later page asks for a few more, those of the second the page before ended in.
    ///   - store: Where the deny list and the date removals were read up to are kept.
    ///   - directory: The directory in `store` of the feed's file, `deny-list`; "operator-feed" by default.
    ///   - clock: The clock the waits before asking again run on.
    ///   - now: The date, which no removal's date may pass when the feed notes how far it has read.
    ///   - log: Where the feed logs, under "moderation-nostr.feed".
    public init(
        pool: RelayPool,
        operators: Set<PublicKey>,
        namespace: String,
        keys: PersonKeys,
        vocabulary: Vocabulary = Vocabulary(),
        pageSize: Int = 250,
        store: some FileStore,
        directory: String = "operator-feed",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.pool = pool
        self.operators = operators
        self.namespace = namespace
        self.keys = keys
        values = vocabulary.values.union([vocabulary.removal])
        removal = vocabulary.removal
        pages = RemovalPages(pageSize: pageSize)
        self.store = store
        self.directory = directory
        let path = "\(directory)/deny-list"
        self.path = path
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "moderation-nostr.feed"
        self.log = log
        (kept, mayKeep) = Self.read(from: store, at: path, log: log)
    }

    deinit {
        reading?.cancel()
        for listener in listeners.values {
            listener.finish()
        }
    }

    // MARK: Following

    /// Starts following the operator's removals, and the labels on what ``follow(_:)`` named. Does nothing when the
    /// feed is started already.
    public func start() async {
        guard !isStarted else { return }
        isStarted = true
        log.info("Starting with \(kept.denyList.subjects.count + kept.denyList.people.count) denied")
        await subscribe()
    }

    /// Stops following, and closes the subscription. What the feed holds stays.
    public func stop() async {
        guard isStarted else { return }
        if let subscription = halt() {
            await pool.unsubscribe(subscription)
        }
        log.info("Stopped")
    }

    /// Stops following at once, so no answer the relays send after it is taken, and gives the subscription to close.
    func halt() -> Subscription? {
        isStarted = false
        generation += 1
        reading?.cancel()
        reading = nil
        let subscription = current
        current = nil
        return subscription
    }

    /// Follows the labels on `subjects`, the ones the app shows now, in place of those it followed before; the
    /// labels of subjects no longer followed are let go.
    ///
    /// The feed asks for them by their addresses, event IDs and people, and those of where they sit, beside the
    /// operator's removals, in a subscription that takes the place of the one before. A photo's or video's own
    /// identifier, or one that's neither an address nor an event ID, such as a conversation's, names nothing a label
    /// targets, and isn't asked for.
    ///
    /// - Parameter subjects: The subjects on screen.
    public func follow(_ subjects: Set<ReportSubject>) async {
        let followed = LabelTargets(subjects, keys: keys)
        let asksAgain = followed.filters(authors: operators, namespace: namespace)
            != targets.filters(authors: operators, namespace: namespace)
        targets = followed
        labelsByID = labelsByID.filter { followed.identifiers.contains($0.key) }
        log.debug("Following \(subjects.count) subjects, \(followed.unfollowable) of their identifiers unfollowable")
        guard isStarted, asksAgain else { return }
        await subscribe()
    }

    // MARK: Reading

    /// The labels on `subject`, and on where it sits, from the operator's pinned keys in its namespace: of a subject
    /// ``follow(_:)`` named, once the relays sent them; none for any other.
    ///
    /// - Parameter subject: The subject the app shows.
    public func labels(for subject: ReportSubject) -> [ContentLabel] {
        (labelsByID[subject.subjectID] ?? []) + (subject.context.flatMap { labelsByID[$0] } ?? [])
    }

    /// The operators as the feed's labels name their issuer: by the app's ``PersonKeys``, or by their key's `npub`
    /// when it knows them by no one. A `VisibilityPolicy` given these people takes the feed's labels.
    public nonisolated var issuers: Set<PersonID> {
        Set(operators.compactMap { LabelTargets.person(for: $0, keys: keys) })
    }

    /// What the operator removed, from every removal the feed has read: subjects by their identifiers, and people
    /// whom a removal named alone. It's kept, so it holds what earlier launches read.
    public var denyList: DenyList {
        kept.denyList
    }

    /// The changes to the labels on followed subjects and to the deny list, as they happen, for as long as the
    /// sequence is iterated. A deny list's change comes once it's kept.
    public func updates() -> AsyncStream<Change> {
        let (stream, continuation) = AsyncStream.makeStream(of: Change.self, bufferingPolicy: .bufferingNewest(256))
        let listener = nextListener
        nextListener += 1
        listeners[listener] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(listener) }
        }
        return stream
    }

    // MARK: Internals

    /// Asks the relays for the feed's filters, in place of what it asked before, and reads their answers.
    private func subscribe() async {
        generation += 1
        let asked = generation
        guard let subscription = await ask(for: asked) else { return }
        reading?.cancel()
        let stopwatch = stopwatch
        let log = log
        reading = Task { [weak self] in
            var subscription = subscription
            // Requests in a row the relays closed before answering whole: only a clean answer starts the count again.
            var failures = 0
            while !Task.isCancelled {
                var asksAtOnce = false
                for await update in subscription {
                    guard let step = await self?.receive(update, for: asked) else { return }
                    if step == .caughtUp || step == .askAgain {
                        failures = 0
                    }
                    if step == .askAgain || step == .waitAndAskAgain {
                        asksAtOnce = step == .askAgain
                        break
                    }
                }
                // The sequence also ends when the feed asks again or stops: then the newer request stands.
                guard await self?.isFollowing(asked) == true else { return }
                if !asksAtOnce {
                    failures += 1
                    let wait = Self.retry.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
                    log.warning("The relays closed the subscription: asking again in \(wait)")
                    do {
                        try await stopwatch.sleep(for: wait)
                    } catch {
                        return
                    }
                }
                guard let next = await self?.ask(for: asked) else { return }
                subscription = next
            }
        }
    }

    /// The subscription to the feed's filters, for the subscription `asked`: the next page of the operator's removals
    /// since the date they were read up to, then the labels on what's followed. Nil when the feed has stopped or asked
    /// again since.
    ///
    /// Each request has an ID of its own, so nothing the relays send for an earlier one, such as the end of its stored
    /// events, counts for it, and the subscription it replaces is closed.
    private func ask(for asked: Int) async -> Subscription? {
        guard isFollowing(asked) else { return nil }
        let removals = pages.page(of: Filter(
            authors: operators,
            kinds: [.label],
            tags: ["L": [namespace], "l": [removal]],
            since: kept.since
        ))
        let filters = [removals] + targets.filters(authors: operators, namespace: namespace)
        let subscription: Subscription
        do {
            subscription = try await pool.subscribe(to: filters)
        } catch {
            log.error("Couldn't follow the operator's labels: \(error)")
            return nil
        }
        guard isFollowing(asked) else {
            // A later request or a stop came while this one was made: they hold what the feed follows now.
            await pool.unsubscribe(subscription)
            return nil
        }
        let replaced = current
        current = subscription
        pages.asked(removals)
        log.debug("Following the operator's labels with \(filters.count) filters")
        if let replaced {
            await pool.unsubscribe(replaced)
        }
        // A later request or a stop that came while the replaced one closed took this one over, as it took `current`.
        return isFollowing(asked) ? subscription : nil
    }

    /// Whether the subscription `asked` is the one the feed follows: it's started, and hasn't asked again since.
    private func isFollowing(_ asked: Int) -> Bool {
        isStarted && asked == generation
    }

    /// What the reading loop does after an update.
    private enum ReadingStep {
        /// Reads on.
        case read
        /// Reads on: the relays answered the request whole, so the count of requests they closed starts again.
        case caughtUp
        /// Asks again at once: the relays answered the request whole, and the feed asks for the next page, or for
        /// what's new once the pages are read.
        case askAgain
        /// Asks again after a wait that grows with each try, for the same page from the same date: a relay closed the
        /// subscription before the relays answered the request whole. The others may keep it open, so the feed
        /// doesn't wait for its sequence to end.
        case waitAndAskAgain
    }

    /// Takes an update of the subscription `asked`, unless the feed has asked again since, and gives what the reading
    /// loop does next.
    private func receive(_ update: SubscriptionUpdate, for asked: Int) -> ReadingStep {
        guard asked == generation else { return .read }
        switch update {
        case .event(let event, _):
            pages.received(event)
            take(event)
            return .read
        case .endOfStoredEvents:
            guard let end = pages.ended() else { return .read }
            storedEventsEnded(end)
            switch end {
            case .cutShort:
                return .waitAndAskAgain
            case .fullPage, .caughtUp(_, asksAgain: true):
                return .askAgain
            case .caughtUp(_, asksAgain: false):
                return .caughtUp
            }
        case .closed(let reason, _):
            pages.closed()
            log.warning("A relay closed the subscription: \(public: reason.code?.rawValue ?? "no code")")
            return .read
        }
    }

    /// Tells every listener about `change`.
    func announce(_ change: Change) {
        for listener in listeners.values {
            listener.yield(change)
        }
    }

    /// Lets go of a listener whose sequence ended.
    private func removeListener(_ listener: Int) {
        listeners[listener] = nil
    }
}
