import NamusKitPlaces

/// How an incident's alerts go: how precise the person's location in them is and how long the first waits for it,
/// how often a newer location follows, and how alerts that don't go are tried again.
///
/// An ``SOS`` takes one as part of its ``SOS/Policy``, and a ``CheckInTimer`` as its policy for missed check-ins.
///
/// ```swift
/// var alerts = AlertPolicy.standard
/// alerts.locationPrecision = .neighborhood
/// alerts.locationUpdateInterval = .seconds(120)
/// ```
public struct AlertPolicy: Sendable, Hashable {
    /// How precise the location in each alert is.
    public var locationPrecision: LocationPrecision
    /// How long the first alert waits for the location before it goes without it, and how long each search for it
    /// may take; a location found later follows at once.
    public var locationTimeLimit: Duration
    /// How old a location may be and still count as where the person is.
    public var maximumLocationAge: Duration
    /// How often a newer location follows while the incident is ongoing; nil sends only the first.
    public var locationUpdateInterval: Duration?
    /// When an alert that didn't go is tried again, and whether the kit ever gives up.
    public var retry: SafetyAlert.RetryPolicy

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - locationPrecision: How precise the location in each alert is; exact by default, so help can find the
    ///     person.
    ///   - locationTimeLimit: How long the first alert waits for a fresh location; 10 seconds by default.
    ///   - maximumLocationAge: How old a location may be and count as where the person is; a minute by default.
    ///   - locationUpdateInterval: How often a newer location follows; every minute by default.
    ///   - retry: When an alert that didn't go is tried again; never giving up by default.
    public init(
        locationPrecision: LocationPrecision = .exact,
        locationTimeLimit: Duration = .seconds(10),
        maximumLocationAge: Duration = .seconds(60),
        locationUpdateInterval: Duration? = .seconds(60),
        retry: SafetyAlert.RetryPolicy = .standard
    ) {
        self.locationPrecision = locationPrecision
        self.locationTimeLimit = locationTimeLimit
        self.maximumLocationAge = maximumLocationAge
        self.locationUpdateInterval = locationUpdateInterval
        self.retry = retry
    }

    /// Up to 10 seconds for an exact location, a newer one every minute, and alerts tried until they go.
    public static let standard = AlertPolicy()
}

extension AlertPolicy {
    /// The policy, for logs: its times, and whether the kit gives up.
    var logDescription: String {
        let updates = locationUpdateInterval.map { "\($0)" } ?? "none"
        let attempts = retry.maximumAttempts.map { "\($0)" } ?? "unlimited"
        let location = "\(locationPrecision.rawValue) within \(locationTimeLimit)"
        return "location \(location), updates \(updates), attempts \(attempts)"
    }
}
