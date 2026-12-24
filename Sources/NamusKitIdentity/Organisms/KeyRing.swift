import Foundation
import NamusKitCore

/// Keeps private keys of one type in a secret store, each under a name an app picks, such as `"main"`.
///
/// ```swift
/// let identities = KeyRing<Identity>(secrets: keychain, namespace: "identities")
/// let identity = try await identities.loadOrCreate(named: "main")
/// let installKeys = KeyRing<SigningKey>(secrets: keychain, namespace: "install-keys")
/// ```
///
/// Each key type gets a namespace of its own. Any type that conforms to ``StoredKey`` can be kept, such as an
/// ``Identity`` or a ``SigningKey``.
///
/// The ring never makes a key over one it couldn't read. When the secret store can't be read, for example a keychain
/// before the device's first unlock, every call rethrows the secret store's error, so the app can wait and try again
/// instead of replacing someone's key. A stored key the ring can't read throws ``IdentityError/malformedStoredData``,
/// or ``IdentityError/unsupportedVersion`` if it doesn't start with the key type's ``StoredKey/storedFormat``, and
/// stays where it is.
///
/// Every key the ring writes is read back. A secret store that took the write but holds something else then fails
/// the call with ``IdentityError/notSaved``, so a key is never handed out unstored. So is the list of names when a name
/// joins it, before the key is written: a list the secret store lost, or another process wrote over it without the
/// name, fails the call the same way and writes no key, so no key is left where ``names()`` and ``removeAll()`` can't
/// find it.
///
/// The ring keeps its list of names under the secret key `<namespace>` and each key under `<namespace>/<name>`, as
/// its ``StoredKey/storedFormat`` byte followed by its ``StoredKey/storedBytes``. A namespace is never empty and has
/// no slash, so rings with different namespaces never share a key. Leave these keys to the ring.
///
/// The ring runs one call at a time, so use one ring per namespace in a process. A secret store shared with an app
/// extension has no write that adds only when absent, so two processes creating the same key at once could each make
/// one; the ring reads its write back and hands out the key the secret store then holds. Let one process create keys;
/// an extension calls ``load(named:)`` and treats nil as not ready yet.
public actor KeyRing<Key: StoredKey> {
    private let secrets: any SecretStore
    private let namespace: String
    private let log: Log

    /// Creates a ring that keeps keys in `secrets`.
    ///
    /// - Parameters:
    ///   - secrets: Where the keys are kept, such as the keychain.
    ///   - namespace: The secret key of the ring's list of names and the start of every key's secret key, one for
    ///     each key type. It must not be empty or contain a slash.
    ///   - log: Where the ring writes what it loads, makes, saves, rotates and removes, and what fails, under
    ///     "identity.key-ring". Names and namespaces are written redacted, and keys never.
    public init(secrets: any SecretStore, namespace: String, log: Log = .disabled) {
        precondition(
            !namespace.isEmpty && !namespace.contains("/"),
            "A key ring's namespace must not be empty or contain a slash."
        )
        self.secrets = secrets
        self.namespace = namespace
        var log = log
        log.category = "identity.key-ring"
        self.log = log
    }

    /// The key stored under `name`, or nil if there's none.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` or ``IdentityError/unsupportedVersion`` if the stored key can't
    ///   be read, or the secret store's error.
    public func load(named name: String) throws -> Key? {
        try reportingFailure(of: .load, named: name) {
            try storedKey(named: name)
        }
    }

    /// The key stored under `name`, made and stored first if there's none.
    ///
    /// It makes one only after the secret store answered that there's none, never when it couldn't be read. After
    /// storing a new key it returns the one the secret store then holds.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` or ``IdentityError/unsupportedVersion`` if stored data can't be
    ///   read, ``IdentityError/notSaved`` if the secret store didn't keep the new key or its name, the error of the key
    ///   type's ``StoredKey/generate()``, or the secret store's error.
    public func loadOrCreate(named name: String) throws -> Key {
        try reportingFailure(of: .loadOrCreate, named: name) {
            if let key = try storedKey(named: name) { return key }
            return try storeNewKey(named: name)
        }
    }

    /// Makes a new key and stores it under `name`.
    ///
    /// - Returns: The key the secret store holds once it's stored.
    /// - Throws: ``IdentityError/alreadyExists`` if a key is stored under `name`, ``IdentityError/malformedStoredData``
    ///   if the list of names can't be read, ``IdentityError/notSaved`` if the secret store didn't keep the new key or
    ///   its name, the error of the key type's ``StoredKey/generate()``, or the secret store's error.
    public func create(named name: String) throws -> Key {
        try reportingFailure(of: .create, named: name) {
            guard try secrets.load(recordKey(for: name)) == nil else { throw IdentityError.alreadyExists }
            return try storeNewKey(named: name)
        }
    }

    /// Stores `key` under `name`, replacing any key stored there.
    ///
    /// Use it to import a key kept elsewhere or to restore a backup. To make a new key, use ``create(named:)`` or
    /// ``loadOrCreate(named:)``, which never replace one; to replace one with a new key, use
    /// ``rotate(named:keepingPreviousAs:)``, which keeps the previous one. If a write fails, the key stored before
    /// stays.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, ``IdentityError/notSaved``
    ///   if the secret store holds another key, or a list without the name, once they're written, or the secret
    ///   store's error.
    public func save(_ key: Key, named name: String) throws {
        try reportingFailure(of: .save, named: name) {
            try store(key, named: name)
        }
        log.info("Saved a key under \(redacted: recordKey(for: name))")
    }

    /// Replaces the key stored under `name` with a new one, and keeps the previous key under `previousName`.
    ///
    /// It stores the previous key under `previousName` before it replaces it, so a failure part way never loses it:
    /// the call either changes nothing or leaves the previous key under both names, and calling it again finishes the
    /// rotation. Keep the previous key while messages sealed or signed with it may still arrive, then remove it with
    /// ``remove(named:)``.
    ///
    /// ```swift
    /// let rotation = try await identities.rotate(named: "main", keepingPreviousAs: "main-previous")
    /// let announcement = try rotation.previous.signingKey.signature(
    ///     for: Data("identity-rotation".utf8) + rotation.current.publicIdentity.rawRepresentation
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - name: The name of the key to replace.
    ///   - previousName: Where to keep the previous key. It must differ from `name`.
    /// - Returns: The previous key and the new one.
    /// - Throws: ``IdentityError/notFound`` if no key is stored under `name`, ``IdentityError/alreadyExists`` if
    ///   another key is stored under `previousName`, ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if stored data can't be read, ``IdentityError/notSaved`` if the secret
    ///   store didn't keep a write, the error of the key type's ``StoredKey/generate()``, or the secret store's error.
    public func rotate(
        named name: String,
        keepingPreviousAs previousName: String
    ) throws -> (previous: Key, current: Key) {
        precondition(name != previousName, "Rotating keeps the previous key under another name.")
        let rotation = try reportingFailure(of: .rotate, named: name) {
            guard let previous = try storedKey(named: name) else { throw IdentityError.notFound }
            if let kept = try storedKey(named: previousName) {
                // A rotation that stopped after keeping the previous key left it under both names. Any other key under
                // `previousName` is one this call mustn't replace.
                guard Self.isSameSecret(kept.storedBytes, previous.storedBytes) else {
                    throw IdentityError.alreadyExists
                }
                log.warning("""
                    Found the previous key already kept under \(redacted: recordKey(for: previousName)): finishing a \
                    rotation that stopped part way
                    """)
            } else {
                try store(previous, named: previousName)
            }
            let current = try Key.generate()
            try store(current, named: name)
            return (previous: previous, current: current)
        }
        log.info("""
            Rotated the key under \(redacted: recordKey(for: name)), keeping the previous under \
            \(redacted: recordKey(for: previousName))
            """)
        return rotation
    }

    /// Removes the key stored under `name`. Removing a name that holds none does nothing.
    ///
    /// - Throws: The secret store's error.
    public func remove(named name: String) throws {
        try reportingFailure(of: .remove, named: name) {
            // The key goes first: a failure after it leaves a name without a key, which `names()` skips and
            // `removeAll()` clears. A list of names that can't be read stays as it is, for `removeAll()` to clear.
            try secrets.remove(recordKey(for: name))
            guard var names = try readableStoredNames() else {
                log.warning("""
                    Left the unreadable list of names in \(redacted: namespace) as it is, for removing every key to \
                    clear
                    """)
                return
            }
            if let index = names.firstIndex(where: { Self.isSameKey($0, name) }) {
                names.remove(at: index)
                try saveNames(names)
            }
        }
        log.info("Removed the key under \(redacted: recordKey(for: name)), if it held one")
    }

    /// The names that hold a key, in ascending order.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's error.
    public func names() throws -> [String] {
        try reportingFailure(of: .listNames, named: nil) {
            let listed = try storedNames()
            let names = try listed.filter { try secrets.load(recordKey(for: $0)) != nil }
            if names.count < listed.count {
                let skipped = listed.count - names.count
                log.debug("Skipped \(skipped) listed names that hold no key in \(redacted: namespace)")
            }
            log.debug("Listed \(names.count) names in \(redacted: namespace)")
            return names
        }
    }

    /// Removes every key in this ring's namespace and the list of their names.
    ///
    /// It's what an app's data wipe runs for this ring; ``wipeStep()`` makes the step. It removes every key the list
    /// names, then the list, and if it fails part way, calling it again finishes the job. It finishes even when the
    /// list can't be read: it removes the list, then throws ``IdentityError/malformedStoredData``, because keys under
    /// names it couldn't read may remain. A complete wipe also clears the secret store itself, as
    /// `KeychainSecretStore.removeAll()` does for every item under its keychain service.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` after removing a list of names it couldn't read, or the secret
    ///   store's error.
    public func removeAll() throws {
        let removedCount = try reportingFailure(of: .removeAll, named: nil) {
            let names = try readableStoredNames()
            for name in names ?? [] {
                try secrets.remove(recordKey(for: name))
            }
            try secrets.remove(namesKey)
            guard let names else { throw IdentityError.malformedStoredData }
            return names.count
        }
        log.info("Removed every key in \(redacted: namespace): \(removedCount)")
    }

    /// The data wipe's step that runs ``removeAll()``, for an app to add to its registry.
    ///
    /// ```swift
    /// registry.add(identities.wipeStep())
    /// ```
    ///
    /// The step's ID is `keys:` followed by the ring's namespace, so two rings make two steps. It runs in the wipe's
    /// `finish` phase, after the steps that may still need the keys, such as one that signs a request asking a server
    /// to delete its copies.
    public nonisolated func wipeStep() -> DataWipe.Step {
        DataWipe.Step("keys:\(namespace)", phase: .finish) { try await self.removeAll() }
    }

    // MARK: - Logging

    /// What the ring was asked to do, as the log says it when it fails.
    private enum Operation: String {
        case load
        case loadOrCreate = "load or create"
        case create
        case save
        case rotate
        case remove
        case listNames = "list the names"
        case removeAll = "remove every key"
    }

    /// Runs `body` and returns what it returns; logs what it throws before throwing it on. A request the ring turns
    /// down, for a name that holds a key already or holds none, is a warning; any other failure is an error.
    private func reportingFailure<Value>(
        of operation: Operation,
        named name: String?,
        _ body: () throws -> Value
    ) throws -> Value {
        do {
            return try body()
        } catch {
            let level: LogLevel = switch error as? IdentityError {
            case .alreadyExists?, .notFound?: .warning
            default: .error
            }
            if let name {
                log.write(
                    "Couldn't \(public: operation.rawValue) the key under \(redacted: recordKey(for: name)): \(error)",
                    at: level
                )
            } else {
                log.write("Couldn't \(public: operation.rawValue) in \(redacted: namespace): \(error)", at: level)
            }
            throw error
        }
    }

    // MARK: - Layout

    private var namesKey: String {
        namespace
    }

    private func recordKey(for name: String) -> String {
        "\(namespace)/\(name)"
    }

    /// Whether two names make the same secret key. Swift's `==` takes differently composed spellings of a character as
    /// one string, but a secret store such as the keychain can tell them apart, so the list compares exact scalars.
    private static func isSameKey(_ first: String, _ second: String) -> Bool {
        first.unicodeScalars.elementsEqual(second.unicodeScalars)
    }

    /// Whether two secrets hold the same bytes, in a time that doesn't depend on where they first differ.
    private static func isSameSecret(_ first: Data, _ second: Data) -> Bool {
        guard first.count == second.count else { return false }
        return zip(first, second).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// How the ring keeps one key: the key type's format byte, then its stored bytes.
    private static func record(of key: Key) -> Data {
        Data([Key.storedFormat]) + key.storedBytes
    }

    /// Opens a stored record: its first byte must be the key type's format.
    private static func key(from record: Data) throws(IdentityError) -> Key {
        guard let format = record.first else { throw .malformedStoredData }
        guard format == Key.storedFormat else { throw .unsupportedVersion }
        return try Key(storedBytes: record.dropFirst())
    }

    /// Lists the name before writing the key: a failure in between leaves a listed name without a key, never a key
    /// that `removeAll()` can't find. Then reads the key back, and fails if the secret store holds something else.
    private func store(_ key: Key, named name: String) throws {
        try list(name)
        let record = Self.record(of: key)
        try secrets.save(record, to: recordKey(for: name))
        guard let held = try secrets.load(recordKey(for: name)), Self.isSameSecret(held, record) else {
            throw IdentityError.notSaved
        }
    }

    /// The key stored under `name`, or nil if there's none.
    private func storedKey(named name: String) throws -> Key? {
        guard let record = try secrets.load(recordKey(for: name)) else {
            log.debug("No key under \(redacted: recordKey(for: name))")
            return nil
        }
        let key = try Self.key(from: record)
        log.debug("Loaded the key under \(redacted: recordKey(for: name))")
        return key
    }

    /// Stores a new key under `name` and returns the one the secret store then holds. They differ only when another
    /// process sharing the secret store stored its own key under the name at the same moment.
    private func storeNewKey(named name: String) throws -> Key {
        let key = try Key.generate()
        do {
            try store(key, named: name)
        } catch IdentityError.notSaved {
            guard let held = try storedKey(named: name) else { throw IdentityError.notSaved }
            log.warning("""
                Another process stored a key under \(redacted: recordKey(for: name)) at the same moment: using its one
                """)
            return held
        }
        log.info("Made a key under \(redacted: recordKey(for: name))")
        return key
    }

    /// Adds `name` to the list of names if it isn't there, and reads the list back. A list that then doesn't name it,
    /// because the secret store lost the write or another process wrote its own list over it, fails with
    /// ``IdentityError/notSaved``; another process's list that names it too is kept.
    private func list(_ name: String) throws {
        var names = try storedNames()
        guard !names.contains(where: { Self.isSameKey($0, name) }) else { return }
        names.append(name)
        try saveNames(names)
        guard try storedNames().contains(where: { Self.isSameKey($0, name) }) else {
            throw IdentityError.notSaved
        }
    }

    private func storedNames() throws -> [String] {
        guard let data = try secrets.load(namesKey) else { return [] }
        guard let names = try? JSONDecoder().decode([String].self, from: data) else {
            throw IdentityError.malformedStoredData
        }
        return names
    }

    /// The stored names, or nil if the list can't be read. The secret store's own errors still throw.
    private func readableStoredNames() throws -> [String]? {
        do {
            return try storedNames()
        } catch IdentityError.malformedStoredData {
            return nil
        }
    }

    private func saveNames(_ names: [String]) throws {
        if names.isEmpty {
            try secrets.remove(namesKey)
        } else {
            try secrets.save(JSONEncoder().encode(names.sorted()), to: namesKey)
        }
    }
}
