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
    private let log: Log

    /// Creates a store over the app's standard defaults.
    ///
    /// - Parameter log: Where the store writes what it reads, saves and removes, under "core.user-defaults". Keys are
    ///   written redacted, and values never.
    public init(log: Log = .disabled) {
        suiteName = nil
        defaults = .standard
        self.log = Self.storeLog(log)
    }

    /// Creates a store over the suite named `suiteName`, such as an app group's identifier.
    ///
    /// Returns nil when the name can't be a suite: the app's own bundle identifier, or the global domain.
    ///
    /// - Parameters:
    ///   - suiteName: The suite's name.
    ///   - log: Where the store writes what it reads, saves and removes, under "core.user-defaults". Keys are written
    ///     redacted, and values and the suite's name never.
    public init?(suiteName: String, log: Log = .disabled) {
        let log = Self.storeLog(log)
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            log.warning("Rejected a suite name: it's the app's own domain or the global one")
            return nil
        }
        self.suiteName = suiteName
        self.defaults = defaults
        self.log = log
    }

    /// The data saved under `key`, or nil when there's none, or when what's there isn't data.
    public func load(_ key: String) -> Data? {
        // One lookup, which also tells the log whether a value that isn't data is there.
        let value = defaults.object(forKey: key)
        if let data = value as? Data {
            log.debug("Loaded \(data.count) bytes under \(redacted: key)")
            return data
        }
        if value != nil {
            log.warning("The value under \(redacted: key) isn't data: reading it as none")
        } else {
            log.debug("Nothing under \(redacted: key)")
        }
        return nil
    }

    /// Saves `data` under `key`, replacing what was there.
    public func save(_ data: Data, to key: String) {
        defaults.set(data, forKey: key)
        log.debug("Saved \(data.count) bytes under \(redacted: key)")
    }

    /// Removes the value saved under `key`. Does nothing when there's none.
    public func remove(_ key: String) {
        defaults.removeObject(forKey: key)
        // The defaults don't say whether a value was there, and a lookup only to tell the log isn't worth its cost.
        log.debug("Removed any value under \(redacted: key)")
    }

    /// Removes every value in the suite or, for the standard defaults, every value the app saved in its own domain.
    ///
    /// Without a suite, a process that has no bundle identifier, such as a command-line tool, has no domain of its own,
    /// so nothing is removed and the failure is logged.
    public func removeAll() {
        guard let domain = suiteName ?? Bundle.main.bundleIdentifier else {
            log.error("Couldn't remove every value: the process has no bundle identifier to name its domain")
            return
        }
        defaults.removePersistentDomain(forName: domain)
        log.info("Removed every value in the \(public: suiteName == nil ? "app's own domain" : "suite")")
    }

    /// A copy of `log` under the store's category.
    private static func storeLog(_ log: Log) -> Log {
        var log = log
        log.category = "core.user-defaults"
        return log
    }
}
