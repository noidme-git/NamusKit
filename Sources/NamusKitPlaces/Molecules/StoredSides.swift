import Foundation
import NamusKitCore

/// The side of each geofence a ``GeofenceMonitor`` keeps across launches, in a key-value store, for a relaunch to
/// compare the system's record with: a crossing made while the app wasn't running shows as the system's side differing
/// from the one kept.
///
/// It holds geofence identifiers, which can name places, so the store must stay on the device. An unknown side isn't
/// kept: a geofence with no side known has no entry.
struct StoredSides: Sendable {
    private let store: any KeyValueStore
    private let key: String
    private let log: Log
    private var sides: [String: RegionState]

    /// Reads the sides kept under `key` in `store`, or starts without any when there are none or they can't be read.
    ///
    /// - Parameter log: The monitor's log, for what's read, kept and forgotten, by redacted identifier.
    init(store: any KeyValueStore, key: String, log: Log) {
        self.store = store
        self.key = key
        self.log = log
        sides = Self.load(from: store, key: key, log: log)
    }

    /// The side kept for the geofence `id`, if any.
    subscript(id: String) -> RegionState? {
        sides[id]
    }

    /// Keeps `side` for the geofence `id`, or forgets the one kept when `side` is nil or unknown. Writes the store only
    /// when the side changes.
    mutating func keep(_ side: RegionState?, for id: String) {
        let side = side == .unknown ? nil : side
        guard sides[id] != side else { return }
        sides[id] = side
        if let side {
            log.debug("Kept \(public: side.rawValue) as the side of \(redacted: id)")
        } else {
            log.debug("Forgot the side kept for \(redacted: id)")
        }
        // A dictionary of strings always encodes.
        if let data = try? JSONEncoder().encode(sides) {
            store.save(data, to: key)
        }
    }

    private static func load(from store: any KeyValueStore, key: String, log: Log) -> [String: RegionState] {
        guard let data = store.load(key) else { return [:] }
        do {
            let sides = try JSONDecoder().decode([String: RegionState].self, from: data)
            log.debug("Read the sides kept for the geofences: \(sides.count)")
            return sides
        } catch {
            log.warning("Couldn't read the sides of the geofences kept before, so starting without them: \(error)")
            return [:]
        }
    }
}
