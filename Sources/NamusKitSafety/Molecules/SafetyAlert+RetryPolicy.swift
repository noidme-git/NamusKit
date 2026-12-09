import Foundation

extension SafetyAlert {
    /// When an alert that didn't go is tried again, and when the kit gives up on it.
    ///
    /// The waits grow from ``initialDelay`` by ``multiplier`` up to ``maximumDelay``, and ``jitter`` makes each one
    /// random, so that many devices failing together, as when the app's server is down, don't all try again together.
    /// No wait is shorter than a second, so a sender that fails at once, such as while the device is offline, can't
    /// keep the kit busy. By default the kit never gives up: an SOS goes on being tried until it goes or the person
    /// says they're safe, and every failure shows in the ``Incident``. With a ``maximumAttempts``, an alert that fails
    /// that many times shows as failed, and goes again only when the app asks, such as from a Try Again button.
    ///
    /// ```swift
    /// // Try every 5 seconds or so at first, then about once a minute, 30 times in all.
    /// let retry = SafetyAlert.RetryPolicy(initialDelay: .seconds(5), maximumAttempts: 30)
    /// ```
    public struct RetryPolicy: Sendable, Hashable {
        /// The wait before the first retry, before jitter.
        public var initialDelay: Duration
        /// The longest the waits grow to, before jitter.
        public var maximumDelay: Duration
        /// How much longer each wait is than the one before; values below 1 count as 1.
        public var multiplier: Double
        /// How much of each wait is random, from 0 to 1.
        ///
        /// At 0 the kit waits exactly the backoff; at 1, anywhere from no time up to the backoff; at 0.5, from half the
        /// backoff up to all of it. Either way, no wait is shorter than a second.
        public var jitter: Double
        /// The most times an alert is tried, the first included, before the kit gives up on it; nil never gives up.
        /// Values below 1 count as 1.
        public var maximumAttempts: Int?

        /// Creates a retry policy.
        ///
        /// - Parameters:
        ///   - initialDelay: The wait before the first retry, before jitter; 2 seconds by default.
        ///   - maximumDelay: The longest the waits grow to, before jitter; a minute by default.
        ///   - multiplier: How much longer each wait is than the one before; 2 by default.
        ///   - jitter: How much of each wait is random, from 0 (none) to 1 (all of it); 0.5 by default.
        ///   - maximumAttempts: The most times an alert is tried before the kit gives up on it; nil, the default,
        ///     never gives up.
        public init(
            initialDelay: Duration = .seconds(2),
            maximumDelay: Duration = .seconds(60),
            multiplier: Double = 2,
            jitter: Double = 0.5,
            maximumAttempts: Int? = nil
        ) {
            self.initialDelay = initialDelay
            self.maximumDelay = maximumDelay
            self.multiplier = multiplier
            self.jitter = jitter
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
    ///   - randomUnit: A random number from 0 up to 1: 0 keeps the whole backoff, and values towards 1 take away up to
    ///     ``jitter`` of it.
    func delay(afterFailures failures: Int, randomUnit: Double) -> Duration {
        let initial = max(initialDelay, .zero)
        let maximum = max(maximumDelay, initial)
        let growth = multiplier.isFinite ? max(multiplier, 1) : 1
        // Worked out in seconds as a double, which grows to infinity rather than overflowing a duration.
        var seconds = initial.seconds * pow(growth, Double(max(failures, 1) - 1))
        if !seconds.isFinite || seconds > maximum.seconds {
            seconds = maximum.seconds
        }
        let spread = jitter.isFinite ? min(1, max(0, jitter)) : 0
        let unit = randomUnit.isFinite ? min(1, max(0, randomUnit)) : 0
        seconds *= 1 - spread * unit
        return max(.seconds(seconds), Self.shortestDelay)
    }
}

extension Duration {
    /// The duration in seconds, as a double.
    var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
