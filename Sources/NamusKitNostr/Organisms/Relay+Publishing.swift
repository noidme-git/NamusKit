import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitRealtime

extension Relay {
    /// Publishes `event`, and returns the relay's answer: accepted, refused with its reason, or why there was none.
    ///
    /// The event first takes a write from the relay's write budget, as its ``Pacing`` sizes it: waiting writes go
    /// from the most urgent to the least, and a priority below `.high` leaves the last writes for more urgent ones.
    /// It then waits its turn in the connection's queue, and goes out once a socket is open. If the socket drops
    /// before the relay answers, it's sent again on the next one; relays answer an event they already have with
    /// `duplicate:`, as accepted. When the relay has credentials, a refusal for want of them waits for the relay's
    /// verdict on them, and the event goes again once a key is accepted. Sent again, it takes no second write.
    ///
    /// The event waits at most the pacing's ``Pacing/maximumWait`` for its write, however slowly the budget refills
    /// and however many writes wait ahead of it; one that waits longer comes back as ``PublishOutcome/timedOut``, and
    /// nothing is sent. From the moment the event has its write, the wait, queue included, lasts at most
    /// ``Configuration/publishTimeout``; a refusal still waiting for credentials then comes back as
    /// ``PublishOutcome/refused(_:)``. A publish whose task is cancelled, or that the relay stops, while it waits for
    /// its write ends at once, and nothing is sent.
    ///
    /// When the relay refuses the event as too many (`rate-limited:`), its count is ahead of the client's: the budget
    /// empties, and every write waits the time the refusal asks for (``RelayReason/retryAfter``), at most the pacing's
    /// ``Pacing/maximumRetryAfter``, or a second when it asks for none, before the budget starts to refill.
    ///
    /// The relay logs an acceptance as info, a publish whose task was cancelled at debug, and every other outcome, a
    /// closed connection's included, as a warning: it's one relay's answer, which the caller can still make good by
    /// publishing again or to other relays. Whether the publish failed is for the caller to say and log, as a
    /// ``RelayPool`` does with its verdict under a ``PublishPlan``, an error when the event is refused.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - priority: How urgent the write is: `.high` for what a person just did, `.normal` by default, `.low` for
    ///     bulk work and events the app publishes again.
    /// - Returns: The relay's answer, or why there was none.
    public func publish(_ event: Event, priority: WriteBudget.Priority = .normal) async -> PublishOutcome {
        if case .closed(let reason) = connection.state {
            log.warning("""
                Didn't publish \(redacted: event.id.hexEncodedString()) to \(redacted: url.absoluteString): the \
                connection is closed (\(public: reason))
                """)
            return .failed(reason)
        }
        lastToken += 1
        let token = lastToken
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<PublishOutcome, Never>) in
                begin(event, priority: priority, token: token, continuation: continuation)
            }
        } onCancel: {
            Task { await self.resolve(event.id, token: token, with: .failed(.cancelled)) }
        }
        if case .refused(let reason) = outcome, reason.code == .rateLimited {
            await holdWrites(asked: reason.retryAfter)
        }
        let eventID = event.id.hexEncodedString()
        switch outcome {
        case .accepted:
            log.info("Event \(redacted: eventID) \(public: outcome) by \(redacted: url.absoluteString)")
        case .failed(.cancelled):
            log.debug("Event \(redacted: eventID) \(public: outcome): its task was cancelled")
        case .refused, .failed, .timedOut:
            log.warning("Event \(redacted: eventID) \(public: outcome) by \(redacted: url.absoluteString)")
        }
        return outcome
    }

    /// Starts one publish of `event`, its outcome to come through `continuation`: it takes a write at `priority` from
    /// the write budget, waiting at most the pacing's ``Pacing/maximumWait``, then writes the event while its timeout
    /// runs. Ending the publish cancels both, the wait for the write included.
    func begin(
        _ event: Event,
        priority: WriteBudget.Priority,
        token: UInt64,
        continuation: CheckedContinuation<PublishOutcome, Never>
    ) {
        guard !Task.isCancelled else {
            continuation.resume(returning: .failed(.cancelled))
            return
        }
        let text = ClientMessage.event(event).encoded()
        let paced = writeBudget
        let writing = Task { [connection] in
            if let paced {
                do throws(Deadline.Ending) {
                    try await takeWrite(at: priority, from: paced.budget, within: paced.pacing.maximumWait)
                } catch .timedOut {
                    giveUpWaiting(for: event.id, token: token, after: paced.pacing.maximumWait)
                    return
                } catch {
                    // The publish ended while it waited for its write; whatever ended it gave its outcome.
                    return
                }
            }
            async let timing: Void = timeOut(event.id, token: token)
            do throws(RealtimeError) {
                try await connection.send(.text(text))
                self.noteWritten(event)
            } catch {
                self.resolve(event.id, token: token, with: .failed(error))
            }
            await timing
        }
        publications[event.id, default: PendingPublication(event: event)].waiters[token] = PublicationWaiter(
            continuation: continuation,
            writing: writing
        )
    }

    /// Paces the relay's events no faster than the write buckets `limits` publish, for the relay's network and for one
    /// key (``RelayLimits/writesPerNetwork``, ``RelayLimits/writesPerKey``): the smallest burst and the slowest refill
    /// of the app's pacing and those buckets, with the app's reserves, a bucket refilling one write in
    /// ``Pacing/maximumRetryAfter`` at the slowest. Buckets as fast or faster leave the app's pacing as it is, and a
    /// relay made without pacing stays without.
    ///
    /// A new pacing makes a new, full budget, which the writes to come take from; writes already waiting keep their
    /// place in the budget they wait in.
    func paceWrites(within limits: RelayLimits) {
        guard let pacing else { return }
        let paced = [limits.writesPerNetwork, limits.writesPerKey]
            .compactMap(\.self)
            .reduce(pacing) { $0.limited(toBurst: $1.burst, refillPerSecond: $1.refillPerSecond) }
        guard paced != writeBudget?.pacing else { return }
        writeBudget = (paced, makeWriteBudget(paced))
        let which = paced == pacing ? "as the app asks" : "as its published write buckets ask"
        log.notice("""
            Pacing writes to \(redacted: url.absoluteString) \(public: which): \(paced.burst) at once, then \
            \(paced.refillPerSecond) a second
            """)
    }

    /// Empties the write budget and holds every write for the wait a refusal as too many asks for, `asked`: at most
    /// the pacing's ``Pacing/maximumRetryAfter``, and a second when it asks for none. Does nothing without pacing.
    private func holdWrites(asked: Duration?) async {
        guard let writeBudget else { return }
        let hold = min(asked ?? .seconds(1), writeBudget.pacing.maximumRetryAfter)
        await writeBudget.budget.exhaust(for: hold)
        log.notice("Holding every write to \(redacted: url.absoluteString) for \(hold): it refused one as too many")
    }

    /// Takes a write at `priority` from `budget`, waiting at most `limit` for it.
    ///
    /// - Throws: `Deadline.Ending.timedOut` when no write comes within `limit`, and `.cancelled` when the publish ends
    ///   first. Either way it takes nothing from the budget, unless the write was granted just as the wait ended, which
    ///   only paces the writes after it slower.
    private func takeWrite(
        at priority: WriteBudget.Priority,
        from budget: WriteBudget,
        within limit: Duration
    ) async throws(Deadline.Ending) {
        try await Deadline.run(
            within: limit,
            on: stopwatch,
            orThrow: { $0 },
            { () async throws(Deadline.Ending) in
                do {
                    try await budget.acquire(priority)
                } catch {
                    throw .cancelled
                }
            }
        )
    }

    /// Ends one publish of the event as timed out, unsent: its write didn't come within `limit`.
    private func giveUpWaiting(for id: Event.ID, token: UInt64, after limit: Duration) {
        log.debug("""
            No write for \(redacted: id.hexEncodedString()) to \(redacted: url.absoluteString) came within \(limit): \
            it isn't sent
            """)
        resolve(id, token: token, with: .timedOut)
    }

    /// Ends one publish of the event once ``Configuration/publishTimeout`` passes without an answer: refused, when a
    /// refusal waits for credentials, or timed out. Ending the publish first cancels the wait.
    private func timeOut(_ id: Event.ID, token: UInt64) async {
        do {
            try await stopwatch.sleep(for: configuration.publishTimeout)
        } catch {
            return
        }
        resolve(id, token: token, with: heldRefusal(of: id).map { .refused($0) } ?? .timedOut)
    }

    /// The event is written: until the relay answers, it's sent again on every new socket.
    func noteWritten(_ event: Event) {
        guard publications[event.id] != nil else { return }
        session.withState { $0.unanswered[event.id] = event }
    }

    /// Ends one publish of the event with `outcome`.
    func resolve(_ id: Event.ID, token: UInt64, with outcome: PublishOutcome) {
        guard var publication = publications[id], let waiter = publication.waiters.removeValue(forKey: token) else {
            return
        }
        if publication.waiters.isEmpty {
            publications[id] = nil
            session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        } else {
            publications[id] = publication
        }
        waiter.finish(with: outcome)
    }

    /// Ends every publish of the event with `outcome`.
    func resolveAll(_ id: Event.ID, with outcome: PublishOutcome) {
        guard let publication = publications.removeValue(forKey: id) else { return }
        session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        for waiter in publication.waiters.values {
            waiter.finish(with: outcome)
        }
    }
}
