import Foundation

/// What came of publishing an event under a plan: each relay's answer, the relays it was deferred at for their health,
/// the plan's verdict on them, and whether that verdict is a rate limit.
///
/// ```swift
/// let result = await pool.publish(event, plan: plan)
/// if let limit = result.rateLimit {
///     pauseSending(for: limit.retryAfter ?? backoff.next())
/// }
/// ```
public struct PublishResult: Sendable, Equatable {
    /// Why the pool kept the event from a relay for now, with `wait`, how long until the relay takes writes again:
    /// the pool's wait, not one the relay asked for.
    public enum Deferral: Sendable, Hashable {
        /// The pool paused writes to the relay after it refused one, as with `rate-limited:` or `blocked:`: no write
        /// goes to it until the pause ends.
        case writesPaused(wait: Duration)

        /// The relay rests after it failed, while another relay can take the write: a write that needs it still goes.
        case resting(wait: Duration)

        /// How long until the relay takes writes again.
        public var wait: Duration {
            switch self {
            case .writesPaused(let wait), .resting(let wait): wait
            }
        }
    }

    /// How the relays take no more of the event for now: what makes a ``PublishVerdict/retry(after:)`` a rate limit
    /// rather than a failure, and how long to wait.
    public enum RateLimit: Sendable, Hashable {
        /// A relay the event was sent to answered `rate-limited:`. Its wait combines the waits the relays asked for
        /// with the time left on the pool's pauses of relays' writes, as the verdict's waits combine: the shortest when
        /// any one relay is enough, so a shorter pause stands for a longer wait asked for, or `nil` when a relay that
        /// answered gave none; the longest when every one is needed, or `nil` when none gave one.
        case answered(retryAfter: Duration?)

        /// No relay that counts answered so: only the pool's pauses on writes, ``Deferral/writesPaused(wait:)``,
        /// hold the event back, until the wait ends.
        case paused(retryAfter: Duration)

        /// How long to wait before the event is sent again; `nil` when a relay that asked for no wait is enough.
        public var retryAfter: Duration? {
            switch self {
            case .answered(let retryAfter): retryAfter
            case .paused(let retryAfter): retryAfter
            }
        }
    }

    /// The ID of the event published.
    public let eventID: Event.ID

    /// The answer of each relay the event was sent to, by URL. A relay it wasn't sent to isn't here: one that would
    /// refuse it, and one in ``deferred``.
    public let outcomes: [URL: PublishOutcome]

    /// The relays the event wasn't sent to for now, by URL, each with why and how long until it takes writes again:
    /// those the pool's ``RelayHealth`` has paused writes to or rests. Each may take the event when it's sent again
    /// after that wait.
    public let deferred: [URL: Deferral]

    /// What the answers mean under the plan: whether the event is published, and if it isn't, what to do next.
    public let verdict: PublishVerdict

    /// Whether the verdict, a retry, is because the relays take no more for now, and how long to wait: `nil` for any
    /// other verdict, and for a retry a relay the plan counts holds back as a failure, with no answer, a failed socket,
    /// or `error:`, or none holds back as a rate limit, as when the event waits only for a relay the pool rests.
    ///
    /// It's set when the verdict is a retry, no relay the verdict counts failed, and at least one answered
    /// `rate-limited:` or has its writes paused by the pool; a relay that took the event, refused it, held it or rests
    /// counts for neither. Waits combine as the verdict's do, each paused relay counted at the time left on its pause:
    /// the shortest when any one relay is enough, `nil` when a relay that answered gave none; the longest when every
    /// one is needed.
    public let rateLimit: RateLimit?

    /// Creates a result, as a pool or a stand-in for one gives it.
    ///
    /// - Parameters:
    ///   - eventID: The ID of the event published.
    ///   - outcomes: The answer of each relay it was sent to.
    ///   - deferred: The relays it wasn't sent to for now, each with why and how long until it takes writes again;
    ///     none by default.
    ///   - verdict: What they mean under the plan.
    ///   - rateLimit: Whether the verdict, a retry, is a rate limit, and how long to wait; none by default.
    public init(
        eventID: Event.ID,
        outcomes: [URL: PublishOutcome],
        deferred: [URL: Deferral] = [:],
        verdict: PublishVerdict,
        rateLimit: RateLimit? = nil
    ) {
        self.eventID = eventID
        self.outcomes = outcomes
        self.deferred = deferred
        self.verdict = verdict
        self.rateLimit = rateLimit
    }
}

// MARK: Reading a rate limit

extension PublishResult.RateLimit {
    /// What one relay's answer, or the pool's deferral of the event at it, says of a rate limit.
    enum Signal: Equatable {
        /// Neither a failure nor a rate limit: it took the event, held it, refused it for good, or wasn't sent it for
        /// another reason, such as a rest.
        case neither

        /// It failed: no answer, a failed socket, or `error:`; or the plan needs it and it isn't there.
        case failure

        /// It answered `rate-limited:`, with the wait it asked for, or `nil` when it gave none.
        case answered(retryAfter: Duration?)

        /// The pool paused writes to it, for the time left on the pause.
        case paused(retryAfter: Duration)

        /// What a relay's `outcome` says, its refusal read as ``RelayReason/meaning(held:)`` reads it with `held`.
        init(_ outcome: PublishOutcome, held: RelayReason.Pattern?) {
            switch outcome {
            case .accepted:
                self = .neither
            case .failed, .timedOut:
                self = .failure
            case .refused(let reason):
                switch reason.meaning(held: held) {
                case .retrySoon: self = .answered(retryAfter: reason.retryAfter)
                case .retryLater: self = .failure
                case .done, .needsLogin, .needsWork, .tooOld, .held, .refused: self = .neither
                }
            }
        }

        /// What the pool's `deferral` says: a pause on writes is a rate limit until it ends; a rest isn't one.
        init(_ deferral: PublishResult.Deferral) {
            switch deferral {
            case .writesPaused(let wait): self = .paused(retryAfter: wait)
            case .resting: self = .neither
            }
        }
    }

    /// The reading of a publish whose verdict is `verdict`, from the signals of the relays the verdict counts: `nil`
    /// unless it's a retry, no relay failed, and one is a rate limit. Their waits combine as the verdict's do,
    /// ``PublishVerdict/combinedWait(of:everyOneNeeded:)``.
    init?(verdict: PublishVerdict, signals: [Signal], everyOneNeeded: Bool) {
        guard case .retry = verdict, !signals.contains(.failure) else { return nil }
        var isAnswered = false
        var waits: [Duration?] = []
        for signal in signals {
            switch signal {
            case .neither, .failure:
                continue
            case .answered(let retryAfter):
                isAnswered = true
                waits.append(retryAfter)
            case .paused(let retryAfter):
                waits.append(retryAfter)
            }
        }
        let wait = PublishVerdict.combinedWait(of: waits, everyOneNeeded: everyOneNeeded)
        if isAnswered {
            self = .answered(retryAfter: wait)
        } else if let wait {
            self = .paused(retryAfter: wait)
        } else {
            // No relay is a rate limit.
            return nil
        }
    }
}
