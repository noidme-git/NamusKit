import Foundation

extension Redactor {
    /// Creates a redactor with the salt kept in `store` under `key`, making and saving a random one the first time.
    ///
    /// A kept salt shorter than 16 bytes is replaced with a new one. When the store can't be read, such as before the
    /// device's first unlock, or can't save a new salt, the redactor hashes with a salt that isn't kept, so its tokens
    /// match only within its lifetime; a salt already kept stays as it was.
    ///
    /// The log says which of these happened, so whoever reads a log knows when its tokens can't be matched with an
    /// earlier launch's. Give it a log without a redactor, as the app's log with one doesn't exist yet:
    ///
    /// ```swift
    /// let startup = Log(category: "app", sink: sink)
    /// let redactor = Redactor(keepingSaltIn: secrets, key: "log.salt", log: startup)
    /// let log = Log(category: "app", sink: sink, redactor: redactor)
    /// ```
    ///
    /// - Parameters:
    ///   - store: Where the salt is kept, such as the keychain.
    ///   - key: The key the salt is kept under.
    ///   - log: Where the redactor writes whether it found, made or couldn't keep its salt, under "core.redactor".
    ///     Neither the salt nor the key is ever written.
    public init(keepingSaltIn store: any SecretStore, key: String, log: Log = .disabled) {
        var log = log
        log.category = "core.redactor"
        let kept: Data?
        do {
            kept = try store.load(key)
        } catch {
            log.warning("Couldn't read the kept salt: \(error); tokens match only until the app quits")
            self.init()
            return
        }
        if let kept, kept.count >= Self.minimumSaltByteCount {
            log.debug("Hashing with the kept salt")
            self.init(salt: kept)
            return
        }
        if kept != nil {
            log.warning("Replacing a kept salt shorter than \(Self.minimumSaltByteCount) bytes")
        }
        let salt = Self.makeSalt()
        do {
            try store.save(salt, to: key)
            log.notice("Kept a new salt: tokens won't match those in logs written before it")
        } catch {
            // A salt the store can't keep still serves this redactor.
            log.warning("Couldn't keep the new salt: \(error); tokens match only until the app quits")
        }
        self.init(salt: salt)
    }
}
