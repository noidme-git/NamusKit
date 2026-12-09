import Foundation
import NamusKitCore

/// One value kept as JSON under one key of a store, so a service picks up where it was at the next launch.
struct SavedValue<Value: Codable>: Sendable {
    /// Where the value is kept.
    let store: any KeyValueStore
    /// The key it's kept under.
    let key: String

    /// The value kept, or nil when there's none.
    ///
    /// - Throws: `DecodingError` when what's kept can't be read as a value, such as one an older version wrote.
    func load() throws -> Value? {
        guard let data = store.load(key) else { return nil }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    /// Keeps `value`, replacing what was kept.
    ///
    /// - Throws: `EncodingError` when the value can't be written as JSON.
    func save(_ value: Value) throws {
        store.save(try JSONEncoder().encode(value), to: key)
    }

    /// Forgets the value kept.
    func remove() {
        store.remove(key)
    }
}
