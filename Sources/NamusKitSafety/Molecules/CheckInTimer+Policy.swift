import NamusKitPlaces

extension CheckInTimer {
    /// How a missed check-in goes to the recipients: how precise its location is and how long it waits for it,
    /// whether newer locations follow, and how alerts that don't go are tried again.
    public struct Policy: Sendable, Hashable {
        /// How precise the location in each alert is.
        public var locationPrecision: LocationPrecision
        /// How long a missed check-in waits for the location before it goes without it, and how long each search for
        /// it may take; a location found later follows at once.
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
        ///   - locationPrecision: How precise the location in each alert is; exact by default.
        ///   - locationTimeLimit: How long a missed check-in waits for the location; 10 seconds by default.
        ///   - maximumLocationAge: How old a location may be and count as where the person is; a minute by default.
        ///   - locationUpdateInterval: How often a newer location follows; nil, the default, sends only the first, as
        ///     a missed check-in is often a forgotten one.
        ///   - retry: When an alert that didn't go is tried again; never giving up by default.
        public init(
            locationPrecision: LocationPrecision = .exact,
            locationTimeLimit: Duration = .seconds(10),
            maximumLocationAge: Duration = .seconds(60),
            locationUpdateInterval: Duration? = nil,
            retry: SafetyAlert.RetryPolicy = .standard
        ) {
            self.locationPrecision = locationPrecision
            self.locationTimeLimit = locationTimeLimit
            self.maximumLocationAge = maximumLocationAge
            self.locationUpdateInterval = locationUpdateInterval
            self.retry = retry
        }

        /// Up to 10 seconds for an exact location, no updates after it, and alerts tried until they go.
        public static let standard = Policy()
    }
}

extension CheckInTimer.Policy {
    /// The policy, for logs: its times, and whether the kit gives up.
    var logDescription: String {
        let updates = locationUpdateInterval.map { "\($0)" } ?? "none"
        let attempts = retry.maximumAttempts.map { "\($0)" } ?? "unlimited"
        let location = "\(locationPrecision.rawValue) within \(locationTimeLimit)"
        return "location \(location), updates \(updates), attempts \(attempts)"
    }
}
