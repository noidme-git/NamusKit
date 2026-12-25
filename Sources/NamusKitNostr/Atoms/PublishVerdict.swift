/// What came of publishing an event under a plan: whether the relays it needed have it, and if they don't, what to
/// do next.
///
/// ```swift
/// switch await pool.publish(event, plan: plan).verdict {
/// case .accepted: markSent()
/// case .held: showInReview()
/// case .retry(let after): sendAgain(after: after ?? backoff.next())
/// case .remake(.tooOld): makeAgainWithTheDateNow()
/// case .remake(.moreWork(let bits)): mineAgain(to: bits)
/// case .refused, .refusedLocally: giveUp()
/// }
/// ```
public enum PublishVerdict: Sendable, Equatable {
    /// Why an event has to be made again before it can be published.
    public enum RemakeReason: Sendable, Equatable {
        /// Its date is too old for a relay, or about to be: make it again with the date now.
        case tooOld

        /// A relay asks for more proof of work (NIP-13): mine it again to `bits` zero bits, within the time limits of
        /// the plan's ``PublishPlan/proofOfWork``, then sign it again.
        case moreWork(bits: Int)
    }

    /// Why an event wasn't sent to a relay at all.
    public enum LocalRefusal: Sendable, Equatable {
        /// Its expiry (NIP-40) has passed: the relay would drop it, and readers should ignore it.
        case expired

        /// Its message is larger than the relay takes.
        case tooLarge
    }

    /// The relays the plan needs have the event.
    case accepted

    /// A relay the plan needs keeps the event but holds it back, as for review: sending it again changes nothing.
    case held(RelayReason)

    /// Send the same event again: after the wait a relay asked for, or `nil` when it gave none, as when it failed,
    /// didn't answer, or wasn't there to send to, or the pool deferred the event at it for its health, as
    /// ``PublishResult/deferred`` says. ``PublishResult/rateLimit`` says whether it's because the relays take no more
    /// for now, and how long that is, a pause the pool keeps on a relay's writes among it.
    case retry(after: Duration?)

    /// A relay the plan needs won't take the event, however often it's sent.
    case refused(RelayReason)

    /// Make the event again, then publish that one.
    case remake(RemakeReason)

    /// The event wasn't sent to a relay the plan needs, because that relay would refuse it.
    case refusedLocally(LocalRefusal)

    /// How several relays' waits combine, as a plan's verdict combines them: the longest when every one is needed,
    /// leaving out those with none; else the shortest, or `nil` when one of them gave none.
    static func combinedWait(of waits: [Duration?], everyOneNeeded: Bool) -> Duration? {
        if everyOneNeeded {
            return waits.compactMap(\.self).max()
        }
        return waits.contains(nil) ? nil : waits.compactMap(\.self).min()
    }

    /// What one relay's `outcome` means for the event, as ``RelayReason/meaning(held:)`` reads a refusal; an
    /// acceptance is accepted, and no answer is retried later. A `pow:` answer is a remake for `moreWork` zero bits,
    /// or final when that's `nil`.
    init(_ outcome: PublishOutcome, held: RelayReason.Pattern?, moreWork: Int?) {
        switch outcome {
        case .accepted:
            self = .accepted
        case .failed, .timedOut:
            self = .retry(after: nil)
        case .refused(let reason):
            switch reason.meaning(held: held) {
            case .done: self = .accepted
            case .retrySoon, .retryLater: self = .retry(after: reason.retryAfter)
            case .tooOld: self = .remake(.tooOld)
            case .held: self = .held(reason)
            case .needsWork: self = moreWork.map { .remake(.moreWork(bits: $0)) } ?? .refused(reason)
            case .needsLogin, .refused: self = .refused(reason)
            }
        }
    }
}

extension PublishVerdict: CustomStringConvertible {
    /// The verdict with the relay's code, never its message: safe to log.
    public var description: String {
        switch self {
        case .accepted: "accepted"
        case .held(let reason): "held (\(reason))"
        case .retry(let after?): "retry after \(after)"
        case .retry(nil): "retry"
        case .refused(let reason): "refused (\(reason))"
        case .remake(.tooOld): "remake (too old)"
        case .remake(.moreWork(let bits)): "remake (more work: \(bits) bits)"
        case .refusedLocally(.expired): "refused locally (expired)"
        case .refusedLocally(.tooLarge): "refused locally (too large)"
        }
    }
}
