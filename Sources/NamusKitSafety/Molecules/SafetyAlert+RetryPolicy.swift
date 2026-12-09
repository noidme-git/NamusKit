import Foundation

extension SafetyAlert {
    /// When an alert that didn't go is tried again, and when the kit gives up on it.
    ///
    /// The waits grow from ``initialDelay`` by ``multiplier`` up to ``maximumDelay``. By default the kit never gives up:
    /// an SOS goes on being tried until it's delivered or the person says they're safe, and every failure shows in the
    /// ``Incident``. With a ``maximumAttempts``, an alert that fails that many times shows as failed, and goes again
    /// only when the app asks, such as from a Try Again button.
    ///
    /// ```swift
    /// // Try every 5 seconds at first, then at most once a minute, 30 times in all.
    /// let retry = SafetyAlert.RetryPolicy(initialDelay: .seconds(5), maximumAttempts: 30)
    /// ```
    public struct RetryPolicy: Sendable, Hashable {
        /// The wait before the first retry.
        public var initialDelay: Duration
        /// The longest the waits grow to.
        public var maximumDelay: Duration
        /// How much longer each wait is than the one before; values below 1 count as 1.
        public var multiplier: Double
        /// The most times an alert is tried, the first included, before the kit gives up on it; nil never gives up.
        /// Values below 1 count as 1.
        public var maximumAttempts: Int?

        /// Creates a retry policy.
        ///
        /// - Parameters:
        ///   - initialDelay: The wait before the first retry; 2 seconds by default.
        ///   - maximumDelay: The longest the waits grow to; a minute by default.
        ///   - multiplier: How much longer each wait is than the one before; 2 by default.
        ///   - maximumAttempts: The most times an alert is tried before the kit gives up on it; nil, the default,
        ///     never gives up.
        public init(
            initialDelay: Duration = .seconds(2),
            maximumDelay: Duration = .seconds(60),
            multiplier: Double = 2,
            maximumAttempts: Int? = nil
        ) {
            self.initialDelay = initialDelay
            self.maximumDelay = maximumDelay
            self.multiplier = multiplier
            self.maximumAttempts = maximumAttempts
        }

        /// Tries again after 2 seconds, then 4, 8 and so on up to a minute between tries, and never gives up.
        public static let standard = RetryPolicy()
    }
}

extension SafetyAlert.RetryPolicy {
    /// Whether an alert that has failed `failures` times is tried again.
    func allowsRetry(afterFailures failures: Int) -> Bool {
        guard let maximumAttempts else { return true }
        return failures < max(maximumAttempts, 1)
    }

    /// The wait before trying an alert again after it failed `failures` times, from one up.
    func delay(afterFailures failures: Int) -> Duration {
        let initial = max(initialDelay, .zero)
        let maximum = max(maximumDelay, initial)
        let growth = multiplier.isNaN ? 1 : max(multiplier, 1)
        // Worked out in seconds as a double, which grows to infinity rather than overflowing a duration.
        let seconds = initial.seconds * pow(growth, Double(max(failures, 1) - 1))
        guard seconds.isFinite, seconds < maximum.seconds else { return maximum }
        return .seconds(seconds)
    }
}

extension Duration {
    /// The duration in seconds, as a double.
    var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
