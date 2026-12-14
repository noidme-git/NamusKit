import NamusKitCore

/// How a call gets its connection back, and when, without throwing away a path that's about to work.
///
/// Two rules keep a connection's pairs:
/// - A connection that hasn't connected yet, and whose ICE hasn't failed, recovers by offering again on the same ICE
///   session: an ICE restart gathers on new sockets and drops every pair being checked, among them, often, the one
///   about to work.
/// - Nothing restarts within ``pairSettleTime`` of ICE selecting a pair: DTLS needs a few round trips on it before the
///   media flows.
///
/// A recovery that doesn't bring the connection back is tried again after ``retryDelay(afterAttempt:)``, half as long
/// again each time, up to ``maximumRetryDelay``.
public struct RecoveryPolicy: Sendable, Hashable {
    /// How a connection recovers.
    public enum Recovery: Sendable, Hashable {
        /// Offer again on the same ICE session, keeping every candidate and pair, and send the candidates again in
        /// case one went astray.
        case renegotiate
        /// Restart ICE: new credentials, new candidates on new sockets, new pairs.
        case restartICE
    }

    /// How long after ICE selects a pair no restart comes.
    public var pairSettleTime: Duration
    /// How long the first recovery gets before it's tried again.
    public var initialRetryDelay: Duration
    /// The longest a recovery waits before it's tried again.
    public var maximumRetryDelay: Duration

    /// Creates a policy.
    public init(
        pairSettleTime: Duration = .seconds(3),
        initialRetryDelay: Duration = .seconds(10),
        maximumRetryDelay: Duration = .seconds(30)
    ) {
        self.pairSettleTime = pairSettleTime
        self.initialRetryDelay = initialRetryDelay
        self.maximumRetryDelay = maximumRetryDelay
    }

    /// Three seconds for a pair to settle; retries after 10 seconds, then half as long again each time, up to 30.
    public static let standard = RecoveryPolicy()

    /// How a connection recovers: an ICE restart once it had connected, as its network may be gone, or when ICE has
    /// failed, as no pair works; otherwise an offer on the same session, which keeps the pairs being checked.
    public func recovery(hasConnected: Bool, hasICEFailed: Bool) -> Recovery {
        hasConnected || hasICEFailed ? .restartICE : .renegotiate
    }

    /// The earliest a recovery due at `due` may run, as times on one stopwatch: no sooner than ``pairSettleTime``
    /// after a pair was selected at `pairSelected`, if one was.
    public func earliestRecovery(due: Duration, pairSelected: Duration?) -> Duration {
        guard let pairSelected else { return due }
        return max(due, pairSelected + pairSettleTime)
    }

    /// How long the `attempt`th recovery (1 for the first) waits before the next: ``initialRetryDelay``, then half as
    /// long again each time, up to ``maximumRetryDelay``, or the first wait when that's shorter. Only the call's two
    /// devices wait, so the waits have no jitter.
    public func retryDelay(afterAttempt attempt: Int) -> Duration {
        let backoff = Backoff(
            initialDelay: initialRetryDelay,
            maximumDelay: max(maximumRetryDelay, initialRetryDelay),
            multiplier: 1.5,
            jitter: 0
        )
        return backoff.delay(afterFailures: attempt, randomUnit: 0)
    }
}

extension RecoveryPolicy.Recovery {
    /// The recovery's name, for logs.
    var logName: String {
        self == .renegotiate ? "renegotiate" : "restart ICE"
    }
}
