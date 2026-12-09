import Foundation
import NamusKitCore

/// Keeps identities in a secret store, each under a name an app picks, such as `"main"`.
///
/// ```swift
/// let identities = IdentityStore(secrets: keychain)
/// let identity = try await identities.loadOrCreate(named: "main")
/// ```
///
/// The store never makes an identity over one it couldn't read. When the secret store can't be read, for example a
/// keychain before the device's first unlock, every call rethrows the secret store's error, so the app can wait and
/// try again instead of replacing someone's identity. A stored identity the store can't read throws
/// ``IdentityError/malformedStoredData``, or ``IdentityError/unsupportedVersion`` if it starts with a version this kit
/// doesn't read, such as one a newer version of the kit wrote, and stays where it is.
///
/// The store keeps its list of names under the secret key `<namespace>` and each identity under `<namespace>/<name>`.
/// A namespace is never empty and has no slash, so stores with different namespaces never share a key. Leave these
/// keys to the store.
///
/// The store runs one call at a time, so use one store per namespace in a process. A secret store shared with an app
/// extension has no write that adds only when absent, so two processes creating the same identity at once could each
/// make one, and the later write would replace the other's. Let one process create identities; an extension calls
/// ``load(named:)`` and treats nil as not ready yet.
public actor IdentityStore {
    private let secrets: any SecretStore
    private let namespace: String
    private let log: Log

    /// Creates a store that keeps identities in `secrets`.
    ///
    /// - Parameters:
    ///   - secrets: Where the keys are kept, such as the keychain.
    ///   - namespace: The secret key of the store's list of names and the start of every identity's key. It must not
    ///     be empty or contain a slash. `"identities"` by default.
    ///   - log: Where the store writes what it loads, makes, saves, rotates and removes, and what fails, under
    ///     "identity.store". Names and fingerprints are written redacted, and keys never.
    public init(secrets: any SecretStore, namespace: String = "identities", log: Log = .disabled) {
        precondition(
            !namespace.isEmpty && !namespace.contains("/"),
            "An identity store's namespace must not be empty or contain a slash."
        )
        self.secrets = secrets
        self.namespace = namespace
        var log = log
        log.category = "identity.store"
        self.log = log
    }

    /// The identity stored under `name`, or nil if there's none.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` or ``IdentityError/unsupportedVersion`` if the stored identity
    ///   can't be read, or the secret store's error.
    public func load(named name: String) throws -> Identity? {
        try reportingFailure(of: .load, named: name) {
            try storedIdentity(named: name)
        }
    }

    /// The identity stored under `name`, made and stored first if there's none.
    ///
    /// It makes one only after the secret store answered that there's none, never when it couldn't be read. After
    /// storing a new identity it returns the one the secret store then holds.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` or ``IdentityError/unsupportedVersion`` if stored data can't be
    ///   read, or the secret store's error.
    public func loadOrCreate(named name: String) throws -> Identity {
        try reportingFailure(of: .loadOrCreate, named: name) {
            if let identity = try storedIdentity(named: name) { return identity }
            return try storeNewIdentity(named: name)
        }
    }

    /// Makes a new identity and stores it under `name`.
    ///
    /// - Returns: The identity the secret store holds once it's stored.
    /// - Throws: ``IdentityError/alreadyExists`` if an identity is stored under `name`,
    ///   ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's error.
    public func create(named name: String) throws -> Identity {
        try reportingFailure(of: .create, named: name) {
            guard try secrets.load(recordKey(for: name)) == nil else { throw IdentityError.alreadyExists }
            return try storeNewIdentity(named: name)
        }
    }

    /// Stores `identity` under `name`, replacing any identity stored there.
    ///
    /// Use it to import keys kept elsewhere or to restore a backup. To make a new identity, use ``create(named:)`` or
    /// ``loadOrCreate(named:)``, which never replace one; to replace one with a new identity, use
    /// ``rotate(named:keepingPreviousAs:)``, which keeps the previous one. If a write fails, the identity stored before
    /// stays.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's error.
    public func save(_ identity: Identity, named name: String) throws {
        try reportingFailure(of: .save, named: name) {
            try store(identity, named: name)
        }
        log.info("Saved identity \(redacted: identity.fingerprint.rawRepresentation) under \(redacted: name)")
    }

    /// Replaces the identity stored under `name` with a new one, and keeps the previous identity under `previousName`.
    ///
    /// It stores the previous identity under `previousName` before it replaces it, so a failure part way never loses
    /// it: the call either changes nothing or leaves the previous identity under both names, and calling it again
    /// finishes the rotation. Keep the previous identity while messages sealed to it may still arrive, sign the new
    /// public identity with its signing key so contacts can trust the change, then remove it with ``remove(named:)``.
    ///
    /// ```swift
    /// let rotation = try await identities.rotate(named: "main", keepingPreviousAs: "main-previous")
    /// let announcement = try rotation.previous.signingKey.signature(
    ///     for: Data("identity-rotation".utf8) + rotation.current.publicIdentity.rawRepresentation
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - name: The name of the identity to replace.
    ///   - previousName: Where to keep the previous identity. It must differ from `name`.
    /// - Returns: The previous identity and the new one.
    /// - Throws: ``IdentityError/notFound`` if no identity is stored under `name`, ``IdentityError/alreadyExists`` if
    ///   another identity is stored under `previousName`, ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if stored data can't be read, or the secret store's error.
    public func rotate(
        named name: String,
        keepingPreviousAs previousName: String
    ) throws -> (previous: Identity, current: Identity) {
        precondition(name != previousName, "Rotating keeps the previous identity under another name.")
        let rotation = try reportingFailure(of: .rotate, named: name) {
            guard let previous = try storedIdentity(named: name) else { throw IdentityError.notFound }
            if let kept = try storedIdentity(named: previousName) {
                // A rotation that stopped after keeping the previous identity left it under both names. Any other
                // identity under `previousName` is one this call mustn't replace.
                guard kept.publicIdentity == previous.publicIdentity else { throw IdentityError.alreadyExists }
                log.warning("""
                    Found the previous identity already kept under \(redacted: previousName): finishing a rotation \
                    that stopped part way
                    """)
            } else {
                try store(previous, named: previousName)
            }
            let current = Identity()
            try store(current, named: name)
            return (previous: previous, current: current)
        }
        let previous = rotation.previous.fingerprint.rawRepresentation
        let current = rotation.current.fingerprint.rawRepresentation
        log.info("""
            Rotated the identity under \(redacted: name) from \(redacted: previous) to \(redacted: current), \
            keeping the previous under \(redacted: previousName)
            """)
        return rotation
    }

    /// Removes the identity stored under `name`. Removing a name that holds none does nothing.
    ///
    /// - Throws: The secret store's error.
    public func remove(named name: String) throws {
        try reportingFailure(of: .remove, named: name) {
            // The identity goes first: a failure after it leaves a name without an identity, which `names()` skips and
            // `removeAll()` clears. A list of names that can't be read stays as it is, for `removeAll()` to clear.
            try secrets.remove(recordKey(for: name))
            guard var names = try readableStoredNames() else {
                log.warning("Left the unreadable list of names as it is, for removing every identity to clear")
                return
            }
            if let index = names.firstIndex(where: { Self.isSameKey($0, name) }) {
                names.remove(at: index)
                try saveNames(names)
            }
        }
        log.info("Removed the identity under \(redacted: name), if it held one")
    }

    /// The names that hold an identity, in ascending order.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's error.
    public func names() throws -> [String] {
        try reportingFailure(of: .listNames, named: nil) {
            let listed = try storedNames()
            let names = try listed.filter { try secrets.load(recordKey(for: $0)) != nil }
            if names.count < listed.count {
                log.debug("Skipped \(listed.count - names.count) listed names that hold no identity")
            }
            log.debug("Listed \(names.count) names")
            return names
        }
    }

    /// Removes every identity in this store's namespace and the list of their names.
    ///
    /// It's what an app's data wipe runs for this store; ``register(into:)`` adds it as a step. It removes every
    /// identity the list names, then the list, and if it fails part way, calling it again finishes the job. It finishes
    /// even when the list can't be read: it removes the list, then throws ``IdentityError/malformedStoredData``,
    /// because identities under names it couldn't read may remain. A complete wipe also clears the secret store
    /// itself, as `KeychainSecretStore.removeAll()` does for every item under its keychain service.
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
        log.info("Removed every identity: \(removedCount)")
    }

    /// Adds a step to `registry` that runs ``removeAll()`` when the app wipes its data.
    ///
    /// The step's ID is `identities:` followed by the store's namespace, so two stores add two steps. It runs in the
    /// wipe's `finish` phase, after the steps that may still need the identities' keys, such as one that signs a
    /// request asking a server to delete its copies.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("identities:\(namespace)", phase: .finish) { try await self.removeAll() })
        log.debug("Added the step that removes every identity to the registry")
    }

    // MARK: - Logging

    /// What the store was asked to do, as the log says it when it fails.
    private enum Operation: String {
        case load
        case loadOrCreate = "load or create"
        case create
        case save
        case rotate
        case remove
        case listNames = "list the names"
        case removeAll = "remove every identity"
    }

    /// Runs `body` and returns what it returns; logs what it throws before throwing it on. A request the store turns
    /// down, for a name that holds an identity already or holds none, is a warning; any other failure is an error.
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
                    "Couldn't \(public: operation.rawValue) the identity under \(redacted: name): \(error)",
                    at: level
                )
            } else {
                log.write("Couldn't \(public: operation.rawValue): \(error)", at: level)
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

    /// Lists the name before writing the identity: a failure in between leaves a listed name without an identity,
    /// never an identity that `removeAll()` can't find.
    private func store(_ identity: Identity, named name: String) throws {
        var names = try storedNames()
        if !names.contains(where: { Self.isSameKey($0, name) }) {
            names.append(name)
            try saveNames(names)
        }
        try secrets.save(IdentityRecord.encode(identity), to: recordKey(for: name))
    }

    /// The identity stored under `name`, or nil if there's none.
    private func storedIdentity(named name: String) throws -> Identity? {
        guard let record = try secrets.load(recordKey(for: name)) else {
            log.debug("No identity under \(redacted: name)")
            return nil
        }
        let identity = try IdentityRecord.decode(record)
        log.debug("Loaded identity \(redacted: identity.fingerprint.rawRepresentation) under \(redacted: name)")
        return identity
    }

    /// Stores a new identity under `name` and returns the one the secret store then holds. They differ only when
    /// another process sharing the secret store stored its own identity under the name at the same moment.
    private func storeNewIdentity(named name: String) throws -> Identity {
        let identity = Identity()
        try store(identity, named: name)
        log.info("Made identity \(redacted: identity.fingerprint.rawRepresentation) under \(redacted: name)")
        guard let held = try storedIdentity(named: name) else {
            log.warning("The secret store didn't keep the new identity under \(redacted: name): returning it as made")
            return identity
        }
        if held.publicIdentity != identity.publicIdentity {
            log.warning("Another process stored an identity under \(redacted: name) at the same moment: using its one")
        }
        return held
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

/// How the store keeps one identity: a format-version byte (1), the signing key's 32-byte seed, then the private
/// agreement key's 32 bytes.
enum IdentityRecord {
    static let version: UInt8 = 1
    static let byteCount = 65

    static func encode(_ identity: Identity) -> Data {
        var record = Data([version])
        record.reserveCapacity(byteCount)
        record.append(identity.signingKey.rawRepresentation)
        record.append(identity.agreementKey.rawRepresentation)
        return record
    }

    static func decode(_ record: Data) throws(IdentityError) -> Identity {
        let bytes = [UInt8](record)
        guard let firstByte = bytes.first else { throw .malformedStoredData }
        guard firstByte == version else { throw .unsupportedVersion }
        guard bytes.count == byteCount,
              let signingKey = try? SigningKey(rawRepresentation: bytes[1 ..< 33]),
              let agreementKey = try? PrivateAgreementKey(rawRepresentation: bytes[33 ..< 65]) else {
            throw .malformedStoredData
        }
        return Identity(signingKey: signingKey, agreementKey: agreementKey)
    }
}
