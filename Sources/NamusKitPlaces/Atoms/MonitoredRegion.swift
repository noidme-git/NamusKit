import Foundation

/// A region the system watches for a ``LocationSource``, as the system keeps it: the circle, and the side of it the
/// device was on when the system last said.
///
/// The system keeps watching regions while the app isn't running, and keeps them across launches, so after a relaunch
/// a source finds them watched already, each with its side. A ``GeofenceMonitor`` takes a geofence back from one of
/// these instead of starting it over, which would lose the side the system knew.
public struct MonitoredRegion: Sendable, Hashable {
    /// The circle the system watches.
    public var region: Region
    /// The side the device was on when the system last said: unknown before it has said.
    public var state: RegionState
    /// When the system saw the device cross onto that side; nil while the side is unknown.
    public var date: Date?

    /// Creates a watched region.
    ///
    /// - Parameters:
    ///   - region: The circle the system watches.
    ///   - state: The side the device was on when the system last said; unknown by default.
    ///   - date: When the system saw the device cross onto that side; nil by default.
    public init(region: Region, state: RegionState = .unknown, date: Date? = nil) {
        self.region = region
        self.state = state
        self.date = date
    }
}
