import Foundation

/// A region the app wants to know the device enters and leaves, such as home or school, under an identifier the app
/// chooses.
///
/// A ``GeofenceMonitor`` has the system watch it, and reports each crossing once it has lasted.
///
/// ```swift
/// let school = Geofence(id: "school", region: Region(center: gate, radius: .meters(200)))
/// try await monitor.add(school)
/// ```
///
/// The system watches a region of less than about 100 metres no more closely than one of 100: smaller ones report
/// late, or not at all.
public struct Geofence: Sendable, Hashable, Codable, Identifiable {
    /// The identifier the app chose, unique among its geofences. It can name a place, so logs write it redacted.
    public var id: String
    /// The circle the geofence watches.
    public var region: Region

    /// Creates a geofence.
    ///
    /// - Parameters:
    ///   - id: The identifier the app chooses, unique among its geofences.
    ///   - region: The circle to watch.
    public init(id: String, region: Region) {
        self.id = id
        self.region = region
    }
}

extension GeofenceMonitor {
    /// The device crossed into or out of a geofence, and stayed on that side for the monitor's debounce.
    public struct Event: Sendable, Hashable {
        /// The geofence's identifier.
        public var geofenceID: String
        /// Which way the device crossed.
        public var crossing: Crossing
        /// When the system first saw the device on the new side.
        public var date: Date

        /// Creates an event.
        ///
        /// - Parameters:
        ///   - geofenceID: The geofence's identifier.
        ///   - crossing: Which way the device crossed.
        ///   - date: When the system first saw the device on the new side.
        public init(geofenceID: String, crossing: Crossing, date: Date) {
            self.geofenceID = geofenceID
            self.crossing = crossing
            self.date = date
        }
    }

    /// Which way the device crossed a geofence's edge.
    public enum Crossing: String, Sendable, Hashable, CaseIterable {
        /// From outside to inside.
        case entered
        /// From inside to outside.
        case exited
    }
}
