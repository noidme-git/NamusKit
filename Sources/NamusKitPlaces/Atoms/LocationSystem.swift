import CoreLocation

/// Core Location as ``SystemLocationSource`` uses it, in the kit's own values: whether Location Services are on, the
/// person's permission, live updates and a region monitor.
///
/// The source's own work, asking and waiting for an answer, passing on each change of permission, following the
/// location until the system stops, and making one monitor and passing on its events, goes through this seam, so its
/// tests drive that work with a stand-in. Core Location's own types, which a test can't make, stay behind it.
protocol LocationSystem: Sendable {
    /// Whether Location Services are on for the whole device. Asking can stall, so it's asked off the main thread.
    var servicesEnabled: Bool { get }

    /// A manager of the permission that reports it to `onChange` as soon as it's made and again at each change. Made
    /// on the main actor, where Core Location's manager reports.
    @MainActor
    func makePermissionManager(onChange: @escaping @Sendable (SystemAuthorization) -> Void) -> any PermissionManager

    /// The device's location as it changes, followed with `configuration`, and in the background when
    /// `inBackground`, until the system stops giving it or the iterating task ends. The configuration is handed to
    /// the work that follows the location.
    func liveUpdates(
        _ configuration: sending CLLocationUpdate.LiveConfiguration,
        inBackground: Bool
    ) -> AsyncThrowingStream<LiveUpdate, any Error>

    /// The region monitor named `name`, which the system keeps across launches.
    func makeMonitor(named name: String) async -> any RegionMonitor
}

/// The person's permission, as a ``LocationSystem`` manages it on the main actor.
@MainActor
protocol PermissionManager: AnyObject, Sendable {
    /// The permission now.
    var authorization: SystemAuthorization { get }

    /// Shows the system's prompt for `scope`. The answer comes as a change, if it changes the permission.
    func request(_ scope: LocationAuthorization.Scope)
}

/// A region monitor of a ``LocationSystem``, which watches circles under identifiers and keeps them across launches.
protocol RegionMonitor: Sendable {
    /// Watches `region` under `identifier`, replacing any region watched under it.
    func add(_ region: Region, identifier: String) async

    /// Stops watching the region under `identifier`.
    func remove(_ identifier: String) async

    /// Every region the monitor keeps, by identifier, with the side its last event gave; nil for one kept as
    /// something other than a circle, which only another user of the monitor's name could have added.
    var regions: [String: MonitoredRegion?] { get async }

    /// The monitor's events as they come, starting with those it held while the app wasn't running.
    func events() async -> AsyncThrowingStream<RegionEvent, any Error>
}

/// The permission as Core Location reports it.
struct SystemAuthorization: Sendable, Equatable {
    /// Whether, and when, the app may have the location.
    var status: CLAuthorizationStatus
    /// Whether Precise Location is on for the app.
    var accuracy: CLAccuracyAuthorization
}

/// One of the system's live updates: a location, if it has one, and the flags it set.
struct LiveUpdate: Sendable, Equatable {
    /// Where the device is, or nil when the update carries no valid location.
    var location: Location?
    /// What the system says about the update, such as that the device is still.
    var diagnostics: SystemDiagnostics
}

/// One of a region monitor's events: what it says about the region, and the flags it set.
struct RegionEvent: Sendable, Equatable {
    /// The region's side.
    var update: RegionUpdate
    /// What the system says about watching the region, such as that the app watches too many.
    var diagnostics: SystemDiagnostics
}
