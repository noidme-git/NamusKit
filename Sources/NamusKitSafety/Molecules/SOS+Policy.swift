extension SOS {
    /// How an SOS goes: the countdown before it, and how its alerts go.
    ///
    /// ```swift
    /// var policy = SOS.Policy.standard
    /// policy.countdown = .seconds(3)
    /// policy.alerts.locationUpdateInterval = .seconds(120)
    /// let sos = SOS(sender: sender, locator: locator, policy: policy)
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long the person has to cancel an SOS before it goes; zero or less sends it at once.
        public var countdown: Duration
        /// How the SOS's alerts go: the location in them, the updates that follow, and the retries. The location's time
        /// limit counts from the start, so the SOS waits for it only past the countdown.
        public var alerts: AlertPolicy

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - countdown: How long the person has to cancel; 5 seconds by default.
        ///   - alerts: How the SOS's alerts go; ``AlertPolicy/standard`` by default, with a location every minute.
        public init(countdown: Duration = .seconds(5), alerts: AlertPolicy = .standard) {
            self.countdown = countdown
            self.alerts = alerts
        }

        /// A 5-second countdown, then ``AlertPolicy/standard``: up to 10 seconds for an exact location, a newer one
        /// every minute, and alerts tried until they go.
        public static let standard = Policy()
    }
}

extension SOS.Policy {
    /// The policy, for logs: its times, and whether the kit gives up.
    var logDescription: String {
        "countdown \(countdown), \(alerts.logDescription)"
    }
}
