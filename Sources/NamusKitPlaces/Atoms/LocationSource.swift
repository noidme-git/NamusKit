/// Where the device's location comes from: the person's permission, the location as it changes, and the regions the
/// system watches for the app.
///
/// ``SystemLocationSource`` is the device's, through Core Location; ``ScriptedLocationSource`` stands in for it in
/// tests and previews, where the test decides where the device is. Apps use a source through the kit's services, a
/// ``Locator``, a ``LocationShare`` and a ``GeofenceMonitor``, which add timeouts, throttling, debouncing and logs, and
/// rarely call it directly.
///
/// Each method does one thing, as the system does it. Every stream is the caller's own: the work behind it, such as
/// following the device's location, runs while the stream is iterated and stops when the iterating task ends.
public protocol LocationSource: Sendable {
    /// What the person lets the app know now.
    var authorization: LocationAuthorization { get async }

    /// Asks the person to let the app have their location for `scope`, if the system can still ask, and returns
    /// what they allow then.
    ///
    /// The system asks only once for each scope. When it can't ask, because the person has answered already, this
    /// returns the present permission at once. Asking for ``LocationAuthorization/Scope/always`` while the app has
    /// while-in-use access shows the prompt, but the system reports the answer only if it changes the permission: so
    /// this returns the present permission at once, and a change arrives through ``authorizationUpdates()``.
    func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization

    /// The present permission, and then each change the person makes, until the iterating task ends.
    func authorizationUpdates() -> AsyncStream<LocationAuthorization>

    /// The device's location as it changes, with each change of permission and each time the location becomes
    /// unavailable, while the stream is iterated.
    ///
    /// The device follows its location only while at least one of these streams is being iterated. The first
    /// location may be one the system kept from earlier, so check its date. The stream ends when the system stops
    /// giving locations for good.
    func locationUpdates() -> AsyncStream<LocationUpdate>

    /// Has the system watch `region` under `identifier`, replacing any region watched under it, and report through
    /// ``regionUpdates()`` whether the device is inside. The system keeps watching while the app isn't running, and,
    /// with always access, wakes it when the device crosses the region's edge. The region starts over: its side is
    /// unknown until the system reports one, even when the same region was watched under `identifier` before.
    func startMonitoring(_ region: Region, identifier: String) async

    /// Stops watching the region under `identifier`. Does nothing when none is watched under it.
    func stopMonitoring(_ identifier: String) async

    /// The regions the system is watching for this source, by identifier, each with the side the device was on when
    /// the system last said, including any it kept watching from an earlier launch.
    ///
    /// The first use of the source's regions in a launch, such as this, may be what has the system pass on the
    /// reports it holds, the crossing that woke the app among them: open ``regionUpdates()`` first, or they go to no
    /// one.
    var monitoredRegions: [String: MonitoredRegion] { get async }

    /// Whether the device is inside each watched region, as the system finds out, until the iterating task ends.
    func regionUpdates() -> AsyncStream<RegionUpdate>
}
