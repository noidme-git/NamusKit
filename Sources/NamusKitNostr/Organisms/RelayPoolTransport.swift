import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitSync

/// Carries a NamusKitSync `Outbox`'s items to Nostr relays: it makes and signs each item's event only when it sends it,
/// sends the same event again until the relays have it, and tells the outbox what their answers mean.
///
/// The outbox keeps what to say, as the app encoded it in each item's payload: an unsigned event, or a rumor and its
/// recipient. When the item is sent, the transport asks the app's `makeEvent` for its event, dated then, signed, and
/// wrapped if it's private:
///
/// ```swift
/// let wrapping = GiftWrapping()
/// let transport = RelayPoolTransport(relays: pool, store: files, log: log) { item, date, _ in
///     let message = try MessageCodec.decode(item.payload)            // the app's own: a rumor and its recipient
///     return try await wrapping.wrap(message.rumor, for: message.recipient, sealedBy: signer, at: date)
/// }
/// let outbox = Outbox(transports: [transport], store: files, log: log)
/// ```
///
/// For an event that isn't wrapped, `Outbox.Item(id:destination:event:priority:)` makes the item, and `makeEvent`
/// reads the event back with ``UnsignedEvent/init(parsing:)``. An item made so for an event with an address, such as a
/// listing, is a version of it: a newer one added while it waits takes its place.
///
/// - **One event per item.** The event's ID is what relays recognise a copy by, so the transport keeps the event it
///   made for each item in its `store` and sends that one again, after a lost answer and after a relaunch, until the
///   relays have it. A signer is asked once per event, not once per try.
/// - **Made again only when it must be.** When the relays answer that the kept event is too old for their dates, or
///   that it needs more proof of work (NIP-13), the transport makes it again within the same send, mining it to the
///   work asked for, and sends that. Its age is the event's own date, so a gift wrap dated back by its spread is made
///   again sooner than one dated when it was made. One send makes the event again at most once for its age and once
///   for its work: an event made in that send that's still too old, or mined and still short of work, ends the try
///   refused, and the error is logged, so a relay whose clock or rules can't be met never starts a loop.
/// - **A destination's new keys.** A wrap kept for an item is sealed to the keys its destination had when it was made,
///   and goes as it is until the relays have it. When those keys change, call ``removeKeptEvents(for:)``, then the
///   outbox's `Outbox.resend(to:)`: each of the destination's items is made again as it's sent, sealed to the new
///   keys, whether the relays took it before or not.
/// - **What the outbox does next.** Accepted and held are `.accepted`: the relay has the event. A rate limit a relay
///   answered, as the result's ``PublishResult/rateLimit`` reads it, is `.rateLimited(retryAfter:)`, with its wait, the
///   waits the relays asked for and the pool's pauses combined, or none, so the outbox leaves the whole transport alone
///   that long; no answer, `error:` whatever wait it gives, and a relay the pool defers the event at for its health,
///   its writes paused or resting, which leaves only that item for later, are `.unavailable`; a refusal, an event the
///   pool kept back as expired or too large, and one still too old or short of work once made again are `.refused`. An
///   event that can't be made because its signer can't answer now, a store is locked, full or slow, or the send was
///   cancelled, is unavailable; one the signer refuses, whose payload `makeEvent` can't read, or whose store fails in a
///   way that lasts, such as a missing entitlement, is refused, so the outbox gives up on it after its attempts.
///
/// It sends each item under the plan its `plan` gives, at the priority the outbox sends it at.
///
/// It writes under the category "nostr.transport": what it makes, keeps and makes again, with item and event IDs
/// redacted, and never an event's content.
public actor RelayPoolTransport: Outbox.Transport {
    /// Makes the event to send for an item: from what its payload says, dated `date`, with the proof of work asked
    /// for, and signed, and wrapped if it's private.
    ///
    /// - Parameters:
    ///   - item: The item to send.
    ///   - date: When it's sent: the event's date, or for a gift wrap the date its spread is counted back from.
    ///   - work: The proof of work to mine the event to before it's signed, as a relay asked for, or `nil` for none
    ///     beyond what the app always does.
    /// - Returns: The event, signed.
    /// - Throws: Why the event can't be made, such as a signer's ``SignerError``. A signer that can't be reached,
    ///   didn't answer in time or was cancelled, a `CancellationError`, and a NamusKitCore `CoreError` that passes,
    ///   `deviceLocked`, `outOfSpace` or `timedOut`, leave the item for later. Any other error refuses this try, a
    ///   `CoreError` that lasts included, such as `missingEntitlement` for a key store the app isn't entitled to.
    public typealias MakeEvent = @Sendable (_ item: Outbox.Item, _ date: Date, _ work: ProofOfWork?) async throws
        -> Event

    let relays: any RelayService
    let journal: SignedEventJournal
    let retention: Duration
    let planFor: @Sendable (Outbox.Item) -> PublishPlan
    let makeEvent: MakeEvent
    let now: @Sendable () -> Date
    let log: Log
    /// Whether this run has dropped the entries past their retention yet.
    var isPruned = false
    /// How many times this run removed the events kept for each destination, so an event made while they were
    /// removed isn't kept.
    var removals: [String: Int] = [:]

    /// Creates a transport over `relays`.
    ///
    /// - Parameters:
    ///   - relays: Where events are published: an app's ``RelayPool``, or an ``InMemoryRelay`` in tests and previews.
    ///   - store: Where the event made for each item is kept until the relays have it, so a relaunch sends the same
    ///     one. It holds signed events, and a private one only wrapped: protect its files as the outbox's.
    ///   - directory: The directory of `store` the events are kept in; one of the transport's own.
    ///   - retention: How long an event is kept at most for an item the relays never took. Make it at least the
    ///     outbox's `Outbox.Policy.lifetime`; the standard policy's by default.
    ///   - plan: The plan each item is published under; any one relay of the pool by default. Its priority is the one
    ///     the outbox sends the item at.
    ///   - now: The date events are made at and kept from.
    ///   - log: Where the transport writes what it makes, keeps and makes again, under the category
    ///     "nostr.transport".
    ///   - makeEvent: Makes an item's event when it's sent.
    public init(
        relays: any RelayService,
        store: some FileStore,
        directory: String = "signed-events",
        retention: Duration = Outbox.Policy.standard.lifetime,
        plan: @escaping @Sendable (Outbox.Item) -> PublishPlan = { _ in PublishPlan() },
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled,
        makeEvent: @escaping MakeEvent
    ) {
        precondition(!directory.isEmpty, "A relay transport keeps its events in a directory of its own.")
        self.relays = relays
        journal = SignedEventJournal(store: store, directory: directory)
        self.retention = retention
        planFor = plan
        self.makeEvent = makeEvent
        self.now = now
        var log = log
        log.category = "nostr.transport"
        self.log = log
    }

    // MARK: Outbox.Transport

    /// True: a relay keeps what it accepts for its readers, so the outbox can fall back to it from a link that
    /// doesn't, and send an item once more after a long wait without a delivery receipt.
    public nonisolated var keepsAcceptedItems: Bool {
        true
    }

    /// Whether a relay the item's plan needs takes events now or once its socket opens, as the relays'
    /// ``RelayService/relaysTakingEvents()`` say: one it must be accepted by, or, when it names none, one it goes to.
    /// Behind a ``RelayPool``, that's a relay connected or connecting, neither resting nor with its writes paused; one
    /// that's closed, waiting to try again, resting or paused doesn't take it.
    public func canCarry(_ item: Outbox.Item) async -> Bool {
        let plan = planFor(item)
        let usable = await relays.relaysTakingEvents()
        let needed = plan.acceptance.relays
        if !needed.isEmpty {
            return !needed.isDisjoint(with: usable)
        }
        return plan.relays.map { !$0.isDisjoint(with: usable) } ?? !usable.isEmpty
    }

    /// Sends the item's event, made now or kept from an earlier try, and says what the relays' answers mean for the
    /// outbox.
    public func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        do {
            return Self.outcome(of: try await publish(item))
        } catch {
            return Self.outcome(ofFailure: error)
        }
    }

    // MARK: Publishing

    /// Publishes the item's event, made now or kept from an earlier try, making it again when the relays ask for that,
    /// and returns the relays' answers: for code that tells held from accepted, which ``send(_:)`` doesn't.
    ///
    /// A verdict of ``PublishVerdict/remake(_:)`` means the event made again in this call was still too old or short
    /// of work: count it as refused. Publish one item at a time, as the outbox sends it.
    ///
    /// - Parameter item: The item to send.
    /// - Returns: The last answers: those to the event made again, when it was.
    /// - Throws: What `makeEvent` throws; the store's error when the kept event can't be read now, such as
    ///   `CoreError.deviceLocked`, and nothing was sent; or `CancellationError` when the task is cancelled before the
    ///   event is made again.
    public func publish(_ item: Outbox.Item) async throws -> PublishResult {
        pruneOncePerRun()
        var plan = planFor(item)
        plan.priority = WriteBudget.Priority(item.priority)
        var (event, isMadeNow) = try await keptOrNewEvent(for: item)
        var isRemadeForWork = false
        while true {
            let result = await relays.publish(event, plan: plan)
            let work: ProofOfWork?
            switch result.verdict {
            case .accepted, .held:
                forget(item)
                return result
            case .retry, .refused, .refusedLocally:
                return result
            case .remake(.tooOld) where !isMadeNow:
                work = nil
            case .remake(.moreWork(let bits)) where !isRemadeForWork:
                var budget = plan.proofOfWork ?? ProofOfWork()
                budget.targetBits = bits
                work = budget
                isRemadeForWork = true
            case .remake:
                log.error("""
                    Gave up on item \(redacted: item.id) this try: the event made for it now is still \
                    \(public: result.verdict)
                    """)
                return result
            }
            try Task.checkCancellation()
            log.warning("Making the event for item \(redacted: item.id) again: \(public: result.verdict)")
            event = try await make(item, work: work)
            isMadeNow = true
        }
    }

    /// The event kept for `item` from an earlier try, or a new one, and whether it's new.
    private func keptOrNewEvent(for item: Outbox.Item) async throws -> (Event, isMadeNow: Bool) {
        let kept: SignedEventJournal.Loaded?
        do {
            kept = try journal.load(item)
        } catch {
            log.warning("Couldn't read the event kept for item \(redacted: item.id): \(error)")
            throw error
        }
        switch kept {
        case .entry(let entry)?:
            log.debug("""
                Sending event \(redacted: entry.event.id.hexEncodedString()) kept for item \(redacted: item.id) again
                """)
            return (entry.event, false)
        case .unreadable(let error)?:
            log.warning("The event kept for item \(redacted: item.id) can't be read back, so it's made again: \(error)")
        case nil:
            break
        }
        return (try await make(item, work: nil), true)
    }

    /// Makes `item`'s event now, with `work`, and keeps it, unless its destination's events were removed meanwhile.
    private func make(_ item: Outbox.Item, work: ProofOfWork?) async throws -> Event {
        let date = now()
        let removalsBefore = removals[item.destination]
        let event: Event
        do {
            event = try await makeEvent(item, date, work)
        } catch {
            log.warning("Couldn't make the event for item \(redacted: item.id): \(error)")
            throw error
        }
        let eventID = event.id.hexEncodedString()
        guard removals[item.destination] == removalsBefore else {
            log.debug("""
                Not keeping event \(redacted: eventID) for item \(redacted: item.id): its destination's events were \
                removed as it was made
                """)
            return event
        }
        do {
            try journal.save(SignedEventJournal.Entry(event: event, madeAt: date), for: item)
        } catch {
            log.warning("Couldn't keep event \(redacted: eventID) for item \(redacted: item.id): \(error)")
        }
        log.debug("Made event \(redacted: eventID) for item \(redacted: item.id)")
        return event
    }

    /// Drops what's kept for `item`, now that the relays have its event.
    private func forget(_ item: Outbox.Item) {
        do {
            try journal.remove(item)
        } catch {
            log.warning("Couldn't remove the event kept for item \(redacted: item.id): \(error)")
        }
    }

    /// Drops the entries kept past their retention, the first time this run publishes.
    private func pruneOncePerRun() {
        guard !isPruned else { return }
        do {
            let removed = try journal.removeEntries(madeBefore: now().addingTimeInterval(-retention.timeInterval))
            isPruned = true
            if removed > 0 {
                log.debug("Removed \(removed) kept event(s) older than \(retention)")
            }
        } catch {
            log.warning("Couldn't remove the kept events older than \(retention): \(error)")
        }
    }

    // MARK: Outcomes

    /// What a publish's result means for the outbox: a rate limit a relay answered holds the whole transport back
    /// for its wait; any other retry, a pause the pool keeps on a relay's writes among them, only the item.
    static func outcome(of result: PublishResult) -> Outbox.SendOutcome {
        switch (result.verdict, result.rateLimit) {
        case (.accepted, _), (.held, _): .accepted
        case (.retry, .answered(let retryAfter)?): .rateLimited(retryAfter: retryAfter)
        case (.retry, _): .unavailable
        case (.refused, _), (.refusedLocally, _), (.remake, _): .refused
        }
    }

    /// What a failure to make or find an item's event means for the outbox: a signer that can't answer now, a send
    /// that was cancelled, and a store that fails only while the device is locked, full or slow leave the item for
    /// later; anything else, such as a store the app isn't entitled to, refuses this try.
    static func outcome(ofFailure error: any Error) -> Outbox.SendOutcome {
        switch error {
        case SignerError.unavailable, SignerError.timedOut, SignerError.cancelled, is CancellationError,
             CoreError.deviceLocked, CoreError.outOfSpace, CoreError.timedOut:
            .unavailable
        default:
            .refused
        }
    }
}

extension Outbox.Item {
    /// Creates an item that says `event`, for a ``RelayPoolTransport`` whose `makeEvent` reads it back with
    /// ``UnsignedEvent/init(parsing:)``, dates it and signs it.
    ///
    /// The item's payload is the event's JSON. When the event has an ``UnsignedEvent/address``, as a replaceable or
    /// addressable one does, that address, `<kind>:<author>:<d>`, is the item's replacement key: a newer version
    /// added for the same destination before the relays have the older takes its place, so an edit made offline goes
    /// instead of the version it edits.
    ///
    /// ```swift
    /// let draft = UnsignedEvent(author: signer.publicKey, kind: .classifiedListing, tags: [.identifier("bike")],
    ///                           content: description, createdAt: .now)
    /// await outbox.add(Outbox.Item(id: edit.id, destination: "relays", event: draft))
    /// ```
    ///
    /// - Parameters:
    ///   - id: A stable identifier, unique among the items for `destination`: one per version.
    ///   - destination: Where the item goes.
    ///   - event: What the item says, unsigned.
    ///   - priority: How urgent the item is; normal by default.
    public init(id: String, destination: String, event: UnsignedEvent, priority: Outbox.Priority = .normal) {
        self.init(
            id: id,
            destination: destination,
            payload: Data(event.jsonText.utf8),
            priority: priority,
            replacementKey: event.address?.tagValue
        )
    }
}

extension WriteBudget.Priority {
    /// The write priority an outbox's item is sent at.
    init(_ priority: Outbox.Priority) {
        switch priority {
        case .low: self = .low
        case .normal: self = .normal
        case .high: self = .high
        }
    }
}
