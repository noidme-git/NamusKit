extension CheckInTimer {
    /// How a missed check-in goes to the recipients: how long it waits for a location, whether newer locations follow,
    /// and how alerts that don't go are tried again.
    public struct Policy: Sendable, Hashable {
        /// How long a missed check-in waits for a fresh location before it goes without one; a location that comes
        /// later follows at once.
        public var locationTimeLimit: Duration
        /// How old a location may be and still count as where the person is.
        public var maximumLocationAge: Duration
        /// How often a newer location follows until the person checks in; nil sends only the first.
        public var locationUpdateInterval: Duration?
        /// When an alert that didn't go is tried again, and whether the kit ever gives up.
        public var retry: SafetyAlert.RetryPolicy

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - locationTimeLimit: How long a missed check-in waits for a fresh location; 10 seconds by default.
        ///   - maximumLocationAge: How old a location may be and count as where the person is; a minute by default.
        ///   - locationUpdateInterval: How often a newer location follows; nil, the default, sends only the first, as
        ///     a missed check-in is often a forgotten one.
        ///   - retry: When an alert that didn't go is tried again; never giving up by default.
        public init(
            locationTimeLimit: Duration = .seconds(10),
            maximumLocationAge: Duration = .seconds(60),
            locationUpdateInterval: Duration? = nil,
            retry: SafetyAlert.RetryPolicy = .standard
        ) {
            self.locationTimeLimit = locationTimeLimit
            self.maximumLocationAge = maximumLocationAge
            self.locationUpdateInterval = locationUpdateInterval
            self.retry = retry
        }

        /// Up to 10 seconds for a location, no updates after it, and alerts tried until they go.
        public static let standard = Policy()
    }
}

extension CheckInTimer.Policy {
    /// The policy, for logs: its times, and whether the kit gives up.
    var logDescription: String {
        let updates = locationUpdateInterval.map { "\($0)" } ?? "none"
        let attempts = retry.maximumAttempts.map { "\($0)" } ?? "unlimited"
        return "location within \(locationTimeLimit), updates \(updates), attempts \(attempts)"
    }
}
