import Foundation

/// A key-value store backed by `UserDefaults`: the app's standard defaults, or a suite such as an app group's, which
/// the app shares with its extensions.
///
/// Values are saved as data, so whatever writes them decides their format. Keep secrets out: use a ``SecretStore``.
///
/// ```swift
/// let settings = UserDefaultsKeyValueStore()
/// let shared = UserDefaultsKeyValueStore(suiteName: "group.com.example.app")
/// ```
public struct UserDefaultsKeyValueStore: KeyValueStore {
    /// The suite's name, or nil for the app's standard defaults.
    public let suiteName: String?

    // Apple documents `UserDefaults` as thread-safe; it just isn't marked `Sendable`.
    private nonisolated(unsafe) let defaults: UserDefaults

    /// Creates a store over the app's standard defaults.
    public init() {
        suiteName = nil
        defaults = .standard
    }

    /// Creates a store over the suite named `suiteName`, such as an app group's identifier.
    ///
    /// Returns nil when the name can't be a suite: the app's own bundle identifier, or the global domain.
    public init?(suiteName: String) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
        self.suiteName = suiteName
        self.defaults = defaults
    }

    /// The data saved under `key`, or nil when there's none, or when what's there isn't data.
    public func load(_ key: String) -> Data? {
        defaults.data(forKey: key)
    }

    /// Saves `data` under `key`, replacing what was there.
    public func save(_ data: Data, to key: String) {
        defaults.set(data, forKey: key)
    }

    /// Removes the value saved under `key`. Does nothing when there's none.
    public func remove(_ key: String) {
        defaults.removeObject(forKey: key)
    }

    /// Removes every value in the suite or, for the standard defaults, every value the app saved in its own domain.
    public func removeAll() {
        guard let domain = suiteName ?? Bundle.main.bundleIdentifier else { return }
        defaults.removePersistentDomain(forName: domain)
    }
}
