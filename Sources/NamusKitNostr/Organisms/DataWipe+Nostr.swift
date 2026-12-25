import Foundation
import NamusKitCore

extension DataWipe.Step {
    /// A withdraw step that takes down, on the relays, what a person posted: it signs a deletion (NIP-09) of what
    /// `posted` names through `signer`, and sends it to every relay `posted` names for it.
    ///
    /// Each relay is sent one deletion that names only what it took, so no relay learns of a post it never had; relays
    /// that took the same posts are sent the same deletion. The step succeeds once every relay has its deletion. One
    /// that refuses it, can't be reached or doesn't answer in time fails the step with
    /// ``NostrError/requestNotTaken(refusals:retries:)`` or the wipe's time limit, so the wipe erases nothing and stays
    /// pending, as ``DataWipe/WithdrawRule/mustSucceed`` says. The deletions are kept in `journal` until every relay
    /// has its own: a resumed wipe, after a relaunch too, sends the same deletion, with the same ID, to the relays that
    /// haven't taken it, and makes it again with the date now only for a relay that finds it too old. Each is kept as
    /// soon as it's signed, so a resumed wipe asks the signer only for those it didn't sign before.
    ///
    /// ```swift
    /// registry.add(DataWipe.Step.nostrDeletion(
    ///     of: { await posts.relaysEachWasPostedTo() },
    ///     relays: pool, signer: signer, journal: settings, log: log
    /// ))
    /// registry.add(DataWipe.Step("nostr.journal", phase: .finish) { settings.remove("nostr.deletion.requests") })
    /// ```
    ///
    /// - Parameters:
    ///   - id: The step's ID; "nostr.deletion" by default.
    ///   - posted: What the person posted, each with every relay it was posted to. It's asked each time the step runs.
    ///     What no deletion of the person's may name, a deletion or another author's address, is left out.
    ///   - relays: Where the deletions are published, such as the app's ``RelayPool``. It must reach every relay
    ///     `posted` names: a pool made with a way to make a relay reaches one it has none for, such as one the app has
    ///     since dropped; a relay it can't reach holds the wipe back.
    ///   - signer: The person's signer, the author of what `posted` names.
    ///   - journal: Where the step keeps the deletions it made until the relays have them, under "<id>.requests". It
    ///     must outlive the app's process, as the wipe's own journal does, and a later phase must erase it, as one
    ///     erases the app's settings in ``DataWipe/Phase/finish``: a wipe that erases anyway leaves there the deletions
    ///     no relay took, which name the person's key and posts.
    ///   - timeLimit: How long the wipe waits for the step; 30 seconds by default.
    ///   - now: The date a deletion is made at.
    ///   - log: Where the step writes what it sends, under "nostr.data-wipe": counts, and relays' hosts redacted.
    /// - Returns: A step in the ``DataWipe/Phase/withdraw`` phase.
    public static func nostrDeletion(
        _ id: String = "nostr.deletion",
        of posted: @escaping @Sendable () async throws -> [DeletionTarget: Set<URL>],
        relays: any RelayService,
        signer: any NostrSigner,
        journal: any KeyValueStore,
        timeLimit: Duration? = .seconds(30),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) -> Self {
        let withdrawal = RelayWithdrawal(
            relays: relays, signer: signer, journal: journal, journalKey: "\(id).requests", now: now, log: log
        )
        return Self(id, phase: .withdraw, timeLimit: timeLimit) {
            try await withdrawal.send(withdrawal.deletions(of: try await posted()))
        }
    }

    /// A withdraw step that asks relays to forget the person (NIP-62): it signs a request to vanish from `scope`
    /// through `signer`, and sends it only to the relays `scope` names, or, for ``VanishScope/everywhere``, to every
    /// relay of `relays`.
    ///
    /// The step succeeds once every one of them has taken it. One that refuses it, can't be reached or doesn't answer
    /// in time fails the step, so the wipe erases nothing and stays pending, as for a deletion's step, which it follows
    /// when it's registered after it. The request is kept in `journal` until they all have it, so a resumed wipe sends
    /// the same one.
    ///
    /// ```swift
    /// registry.add(DataWipe.Step.requestToVanish(
    ///     from: .relays([appRelay]), relays: pool, signer: signer, journal: settings, log: log
    /// ))
    /// ```
    ///
    /// - Parameters:
    ///   - id: The step's ID; "nostr.vanish" by default.
    ///   - scope: The relays that are to forget the person.
    ///   - reason: Why, for the relays' operators to read; empty by default.
    ///   - relays: Where the request is published, such as the app's ``RelayPool``. It must reach every relay `scope`
    ///     names, as for a deletion's step.
    ///   - signer: The person's signer.
    ///   - journal: Where the step keeps the request it made until the relays have it, under "<id>.requests". It must
    ///     outlive the app's process, and a later phase must erase it, as for a deletion's step.
    ///   - timeLimit: How long the wipe waits for the step; 30 seconds by default.
    ///   - now: The date the request is made at: the person's events dated before it go.
    ///   - log: Where the step writes what it sends, under "nostr.data-wipe": counts, and relays' hosts redacted.
    /// - Returns: A step in the ``DataWipe/Phase/withdraw`` phase.
    public static func requestToVanish(
        _ id: String = "nostr.vanish",
        from scope: VanishScope,
        reason: String = "",
        relays: any RelayService,
        signer: any NostrSigner,
        journal: any KeyValueStore,
        timeLimit: Duration? = .seconds(30),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) -> Self {
        let withdrawal = RelayWithdrawal(
            relays: relays, signer: signer, journal: journal, journalKey: "\(id).requests", now: now, log: log
        )
        let request = RelayWithdrawal.Request.requestToVanish(from: scope, reason: reason, by: signer.publicKey)
        return Self(id, phase: .withdraw, timeLimit: timeLimit) {
            try await withdrawal.send([request])
        }
    }
}

/// What a withdraw step sends: requests signed through the person's signer, each published to the relays it's for,
/// and kept in a journal until they all have it, so a resumed wipe sends the same request to those that don't.
struct RelayWithdrawal: Sendable {
    /// Where a request is published: to one relay, or to every relay of the service at once.
    enum Destination: Sendable, Hashable, Codable {
        /// The relay at this URL, which must take it.
        case relay(URL)
        /// Every relay of the service, which must all take it.
        case everyRelay

        /// The plan a request is published to the destination under: urgent, as the person asked for it.
        var plan: PublishPlan {
            switch self {
            case .relay(let url): PublishPlan(relays: [url], acceptance: .these([url]), priority: .high)
            case .everyRelay: PublishPlan(acceptance: .all, priority: .high)
            }
        }
    }

    /// A request to send: the event, made for a date, and where it goes.
    struct Request: Sendable {
        /// Where it goes.
        let destinations: Set<Destination>
        /// The request, unsigned, made at a date.
        let make: @Sendable (Date) throws(NostrError) -> UnsignedEvent

        /// Whether `event` is this request, made at its date.
        func made(_ event: Event) -> Bool {
            (try? make(event.createdAt).id) == event.id
        }

        /// One deletion for each set of targets some relays took, naming them in a fixed order, so the same targets
        /// make the same deletion at a date, for the relays that took them.
        static func deletions(of posted: [DeletionTarget: Set<URL>], by author: PublicKey) -> [Self] {
            var held: [URL: Set<DeletionTarget>] = [:]
            for (target, urls) in posted {
                for url in urls {
                    held[url, default: []].insert(target)
                }
            }
            var relaysHolding: [Set<DeletionTarget>: Set<Destination>] = [:]
            for (url, targets) in held {
                relaysHolding[targets, default: []].insert(.relay(url))
            }
            return relaysHolding.map { targets, destinations in
                var events: [Event.ID: Event.Kind] = [:]
                var addresses: [Event.Address] = []
                for target in targets {
                    switch target {
                    case .event(let id, let kind): events[id] = kind
                    case .address(let address): addresses.append(address)
                    }
                }
                let ids = events.keys.sorted { $0.hexEncodedString() < $1.hexEncodedString() }
                let kinds = Set(events.values)
                let sortedAddresses = addresses.sorted { $0.tagValue < $1.tagValue }
                return Self(destinations: destinations) { date throws(NostrError) in
                    try UnsignedEvent.deletion(
                        of: ids, kinds: kinds, addresses: sortedAddresses, by: author, createdAt: date
                    )
                }
            }
        }

        /// A request that the relays of `scope` forget `author`, for those relays, or for every relay at once.
        static func requestToVanish(from scope: VanishScope, reason: String, by author: PublicKey) -> Self {
            let destinations: Set<Destination> = switch scope {
            case .relays(let urls): Set(urls.map(Destination.relay))
            case .everywhere: [.everyRelay]
            }
            return Self(destinations: destinations) { date throws(NostrError) in
                try UnsignedEvent.requestToVanish(from: scope, by: author, reason: reason, createdAt: date)
            }
        }
    }

    /// A request signed for a wipe, kept until every destination has it.
    struct Kept: Sendable, Codable {
        /// The request, signed.
        var event: Event
        /// The destinations that have it.
        var taken: Set<Destination>
    }

    let relays: any RelayService
    let signer: any NostrSigner
    let journal: any KeyValueStore
    let journalKey: String
    let now: @Sendable () -> Date
    let log: Log

    init(
        relays: any RelayService,
        signer: any NostrSigner,
        journal: any KeyValueStore,
        journalKey: String,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.relays = relays
        self.signer = signer
        self.journal = journal
        self.journalKey = journalKey
        self.now = now
        var log = log
        log.category = "nostr.data-wipe"
        self.log = log
    }

    /// One deletion for each set of targets some relays took, as ``Request/deletions(of:by:)`` makes them, of the
    /// targets a deletion by the signer may name: the others are left out, and counted in the log.
    func deletions(of posted: [DeletionTarget: Set<URL>]) -> [Request] {
        let author = signer.publicKey
        let nameable = posted.filter { $0.key.isNameable(by: author) }
        if nameable.count < posted.count {
            log.warning("Left out \(posted.count - nameable.count) post(s) no deletion of the person's may name")
        }
        return Request.deletions(of: nameable, by: author)
    }

    /// Sends each of `requests` to its destinations that haven't taken it: as it was signed before, when the journal
    /// keeps it, or signed now. The journal keeps them, each from when it's signed, and forgets those no longer asked
    /// for, until every destination has its request. Once the step is cancelled, as when the wipe leaves it behind,
    /// nothing more is written there.
    ///
    /// - Throws: ``NostrError/requestNotTaken(refusals:retries:)`` when a destination hasn't taken its request, what
    ///   signing throws, and `CancellationError` once the step is cancelled.
    func send(_ requests: [Request]) async throws {
        let earlier = keptRequests()
        var sendings: [(request: Request, kept: Kept)] = []
        var unsigned: [Request] = []
        for request in requests {
            if let kept = earlier.first(where: { request.made($0.event) }) {
                sendings.append((request, kept))
            } else {
                unsigned.append(request)
            }
        }
        log.info("Sending \(requests.count) request(s), \(sendings.count) kept from an earlier try")
        try keep(sendings.map(\.kept))
        for request in unsigned {
            sendings.append((request, Kept(event: try await sign(request), taken: [])))
            try keep(sendings.map(\.kept))
        }
        var refusals = 0
        var retries = 0
        for index in sendings.indices {
            let (kept, notTaken) = try await deliver(sendings[index].kept, of: sendings[index].request)
            sendings[index].kept = kept
            try keep(sendings.map(\.kept))
            for verdict in notTaken.values {
                switch verdict {
                case .retry, .remake: retries += 1
                case .held, .refused, .refusedLocally: refusals += 1
                case .accepted: break
                }
            }
        }
        guard refusals + retries == 0 else {
            log.warning("""
                \(refusals) destination(s) refused a request and \(retries) may take it later: the wipe stays pending
                """)
            throw NostrError.requestNotTaken(refusals: refusals, retries: retries)
        }
        journal.remove(journalKey)
        log.info("Every destination took its request: \(sendings.count) request(s)")
    }

    /// Sends `kept`'s event to the destinations of `request` that haven't taken it, and to those that find it too old
    /// the request made again with the date now, which is kept from then on.
    ///
    /// - Returns: The request as it's kept now, and the verdict of each destination that hasn't taken it.
    private func deliver(_ kept: Kept, of request: Request) async throws -> (Kept, [Destination: PublishVerdict]) {
        var kept = kept
        var verdicts = await publish(kept.event, to: request.destinations.subtracting(kept.taken))
        let tooOld = Set(verdicts.filter { $0.value == .remake(.tooOld) }.keys)
        if !tooOld.isEmpty {
            log.notice("\(tooOld.count) destination(s) found a request too old: making it again with the date now")
            kept.event = try await sign(request)
            verdicts.merge(await publish(kept.event, to: tooOld)) { _, again in again }
        }
        kept.taken.formUnion(verdicts.filter { $0.value == .accepted }.keys)
        let notTaken = verdicts.filter { $0.value != .accepted }
        for (destination, verdict) in notTaken {
            switch destination {
            case .relay(let url):
                let host = url.host() ?? url.absoluteString
                log.warning("\(redacted: host) hasn't taken a request: \(public: verdict)")
            case .everyRelay:
                log.warning("Not every relay has taken a request: \(public: verdict)")
            }
        }
        return (kept, notTaken)
    }

    /// `request` made with the date now, signed by the person's signer.
    private func sign(_ request: Request) async throws -> Event {
        try await request.make(now()).signed(by: signer)
    }

    /// Publishes `event` to each of `destinations` at once, and gives each one's verdict.
    private func publish(_ event: Event, to destinations: Set<Destination>) async -> [Destination: PublishVerdict] {
        await withTaskGroup(of: (Destination, PublishVerdict).self) { group in
            for destination in destinations {
                group.addTask { [relays] in
                    (destination, await relays.publish(event, plan: destination.plan).verdict)
                }
            }
            var verdicts: [Destination: PublishVerdict] = [:]
            for await (destination, verdict) in group {
                verdicts[destination] = verdict
            }
            return verdicts
        }
    }

    /// The requests the journal keeps from an earlier try, or none when it keeps none it can read.
    private func keptRequests() -> [Kept] {
        guard let data = journal.load(journalKey) else { return [] }
        guard let kept = try? JSONDecoder().decode([Kept].self, from: data) else {
            log.notice("The journal's requests can't be read: making them again")
            return []
        }
        return kept
    }

    /// Keeps `requests` in the journal, in place of what it kept, unless the step is cancelled: a wipe that left it
    /// behind may have erased the journal since, which the step mustn't fill again.
    ///
    /// - Throws: `CancellationError` once the step is cancelled.
    private func keep(_ requests: [Kept]) throws {
        try Task.checkCancellation()
        do {
            journal.save(try JSONEncoder().encode(requests), to: journalKey)
        } catch {
            log.error("Couldn't keep the requests in the journal: \(error)")
        }
    }
}
