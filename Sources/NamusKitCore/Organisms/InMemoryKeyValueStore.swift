import Foundation
import Synchronization

/// A key-value store that keeps its values in memory, for tests and previews.
///
/// It behaves like ``UserDefaultsKeyValueStore`` without touching the app's defaults, and forgets everything when
/// it's released.
public final class InMemoryKeyValueStore: KeyValueStore {
    private let values: Mutex<[String: Data]>

    /// Creates a store holding `values`.
    public init(_ values: [String: Data] = [:]) {
        self.values = Mutex(values)
    }

    /// The data saved under `key`, or nil when there's none.
    public func load(_ key: String) -> Data? {
        values.withLock { $0[key] }
    }

    /// Saves `data` under `key`, replacing what was there.
    public func save(_ data: Data, to key: String) {
        values.withLock { $0[key] = data }
    }

    /// Removes the data saved under `key`. Does nothing when there's none.
    public func remove(_ key: String) {
        values.withLock { $0[key] = nil }
    }

    /// Removes every value.
    public func removeAll() {
        values.withLock { $0.removeAll() }
    }
}
