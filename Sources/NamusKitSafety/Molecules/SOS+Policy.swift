import NamusKitPlaces

extension SOS {
    /// How an SOS goes: the countdown before it, how precise its location is and how long it waits for it, how often
    /// the location follows, and how alerts that don't go are tried again.
    ///
    /// ```swift
    /// var policy = SOS.Policy.standard
    /// policy.countdown = .seconds(3)
    /// policy.locationUpdateInterval = .seconds(120)
    /// let sos = SOS(sender: sender, locator: locator, policy: policy)
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long the person has to cancel an SOS before it goes; zero or less sends it at once.
        public var countdown: Duration
        /// How precise the location in each alert is.
        public var locationPrecision: LocationPrecision
        /// How long, from the start, the SOS waits for the location before it goes without it, and how long each
        /// search for it may take. It waits only past the countdown, and a location found later follows at once.
        public var locationTimeLimit: Duration
        /// How old a location may be and still count as where the person is.
        public var maximumLocationAge: Duration
        /// How often a newer location follows while the SOS is on; nil sends only the first.
        public var locationUpdateInterval: Duration?
        /// When an alert that didn't go is tried again, and whether the kit ever gives up.
        public var retry: SafetyAlert.RetryPolicy

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - countdown: How long the person has to cancel; 5 seconds by default.
        ///   - locationPrecision: How precise the location in each alert is; exact by default, so help can find the
        ///     person.
        ///   - locationTimeLimit: How long, from the start, the SOS waits for a fresh location; 10 seconds by default.
        ///   - maximumLocationAge: How old a location may be and count as where the person is; a minute by default.
        ///   - locationUpdateInterval: How often a newer location follows; every minute by default.
        ///   - retry: When an alert that didn't go is tried again; never giving up by default.
        public init(
            countdown: Duration = .seconds(5),
            locationPrecision: LocationPrecision = .exact,
            locationTimeLimit: Duration = .seconds(10),
            maximumLocationAge: Duration = .seconds(60),
            locationUpdateInterval: Duration? = .seconds(60),
            retry: SafetyAlert.RetryPolicy = .standard
        ) {
            self.countdown = countdown
            self.locationPrecision = locationPrecision
            self.locationTimeLimit = locationTimeLimit
            self.maximumLocationAge = maximumLocationAge
            self.locationUpdateInterval = locationUpdateInterval
            self.retry = retry
        }

        /// A 5-second countdown, up to 10 seconds for an exact location, a location every minute, and alerts tried
        /// until they go.
        public static let standard = Policy()
    }
}

extension SOS.Policy {
    /// The policy, for logs: its times, and whether the kit gives up.
    var logDescription: String {
        let updates = locationUpdateInterval.map { "\($0)" } ?? "none"
        let attempts = retry.maximumAttempts.map { "\($0)" } ?? "unlimited"
        return """
            countdown \(countdown), location \(locationPrecision.rawValue) within \(locationTimeLimit), \
            updates \(updates), attempts \(attempts)
            """
    }
}
