import Foundation
import NamusKitCore

extension SafetyAlert {
    /// When an alert that didn't go is tried again, and when the kit gives up on it.
    ///
    /// The waits come from ``backoff``, NamusKitCore's `Backoff`: they grow from its first wait up to its longest, and
    /// its jitter makes each one random, so that many devices failing together, as when the app's server is down, don't
    /// all try again together. A longest wait shorter than the first counts as the first, and no wait is shorter than a
    /// second, so a sender that fails at once, such as while the device is offline, can't keep the kit busy. By default
    /// the kit never gives up: an SOS goes on being tried until it goes or the person says they're safe, and every
    /// failure shows in the ``Incident``. With a ``maximumAttempts``, an alert that fails that many times shows as
    /// failed, and goes again only when the app asks, such as from a Try Again button.
    ///
    /// ```swift
    /// // Try every 5 seconds or so at first, then about once a minute, 30 times in all.
    /// let retry = SafetyAlert.RetryPolicy(
    ///     backoff: Backoff(initialDelay: .seconds(5), maximumDelay: .seconds(60)),
    ///     maximumAttempts: 30
    /// )
    /// ```
    public struct RetryPolicy: Sendable, Hashable {
        /// The waits between tries, before the one-second floor.
        public var backoff: Backoff
        /// The most times an alert is tried, the first included, before the kit gives up on it; nil never gives up.
        /// Values below 1 count as 1.
        public var maximumAttempts: Int?

        /// Creates a retry policy.
        ///
        /// - Parameters:
        ///   - backoff: The waits between tries: by default from 2 seconds, doubling up to a minute, each between half
        ///     and all of its length.
        ///   - maximumAttempts: The most times an alert is tried before the kit gives up on it; nil, the default,
        ///     never gives up.
        public init(
            backoff: Backoff = Backoff(initialDelay: .seconds(2), maximumDelay: .seconds(60)),
            maximumAttempts: Int? = nil
        ) {
            self.backoff = backoff
            self.maximumAttempts = maximumAttempts
        }

        /// Tries again after 1 to 2 seconds, then after waits that double up to about a minute, and never gives up.
        public static let standard = RetryPolicy()
    }
}

extension SafetyAlert.RetryPolicy {
    /// The shortest wait between tries, whatever the policy says.
    static let shortestDelay = Duration.seconds(1)

    /// Whether an alert that has failed `failures` times is tried again.
    func allowsRetry(afterFailures failures: Int) -> Bool {
        guard let maximumAttempts else { return true }
        return failures < max(maximumAttempts, 1)
    }

    /// The wait before trying an alert again after it failed `failures` times, from one up, with jitter applied.
    ///
    /// - Parameters:
    ///   - failures: How many times the alert has failed.
    ///   - randomUnit: A random number from 0 up to 1 for the backoff's jitter.
    func delay(afterFailures failures: Int, randomUnit: Double) -> Duration {
        var backoff = backoff
        backoff.maximumDelay = max(backoff.maximumDelay, backoff.initialDelay)
        return max(backoff.delay(afterFailures: failures, randomUnit: randomUnit), Self.shortestDelay)
    }
}

extension Duration {
    /// The duration in seconds, as a double.
    var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
