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
/// try again instead of replacing someone's identity. Stored data the store can't read throws
/// ``IdentityError/malformedStoredData`` and stays where it is.
///
/// Each identity lives under the secret key `<namespace>.<name>`, and the list of names under `<namespace>` itself,
/// so ``removeAll()`` can find every identity. Use one store per namespace in a process; the store runs one call
/// at a time.
public actor IdentityStore {
    private let secrets: any SecretStore
    private let namespace: String

    /// Creates a store that keeps identities in `secrets`.
    ///
    /// - Parameters:
    ///   - secrets: Where the keys are kept, such as the keychain.
    ///   - namespace: The prefix of every secret key the store uses, so it shares the secret store safely with other
    ///     code. `"identities"` by default.
    public init(secrets: any SecretStore, namespace: String = "identities") {
        self.secrets = secrets
        self.namespace = namespace
    }

    /// The identity stored under `name`, or nil if there's none.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the stored data can't be read, or the secret store's error.
    public func load(named name: String) throws -> Identity? {
        guard let record = try secrets.data(for: recordKey(for: name)) else { return nil }
        return try IdentityRecord.decode(record)
    }

    /// The identity stored under `name`, made and stored first if there's none.
    ///
    /// It makes one only after the secret store answered that there's none, never when it couldn't be read.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the stored data can't be read, or the secret store's error.
    public func loadOrCreate(named name: String) throws -> Identity {
        if let identity = try load(named: name) { return identity }
        let identity = Identity()
        try store(identity, named: name)
        return identity
    }

    /// Makes a new identity and stores it under `name`.
    ///
    /// - Throws: ``IdentityError/alreadyExists`` if an identity is stored under `name`, or the secret store's
    ///   error.
    public func create(named name: String) throws -> Identity {
        guard try secrets.data(for: recordKey(for: name)) == nil else { throw IdentityError.alreadyExists }
        let identity = Identity()
        try store(identity, named: name)
        return identity
    }

    /// Stores `identity` under `name`, replacing any identity stored there.
    ///
    /// Use it to import keys kept elsewhere or to restore a backup. To make a new identity, use ``create(named:)`` or
    /// ``loadOrCreate(named:)``, which never replace one.
    ///
    /// - Throws: The secret store's error.
    public func save(_ identity: Identity, named name: String) throws {
        try store(identity, named: name)
    }

    /// Replaces the identity stored under `name` with a new one, in one write.
    ///
    /// The previous identity is returned too, so the app can sign the new public identity with the previous signing
    /// key, or keep the previous identity elsewhere to open messages sealed to it while they're still arriving.
    /// The new identity has a different fingerprint.
    ///
    /// - Throws: ``IdentityError/notFound`` if no identity is stored under `name`,
    ///   ``IdentityError/malformedStoredData`` if it can't be read, or the secret store's error.
    @discardableResult
    public func rotate(named name: String) throws -> (previous: Identity, current: Identity) {
        guard let previous = try load(named: name) else { throw IdentityError.notFound }
        let current = Identity()
        try store(current, named: name)
        return (previous, current)
    }

    /// Removes the identity stored under `name`. Removing a name that holds none does nothing.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's
    ///   error.
    public func remove(named name: String) throws {
        // The identity goes first: a failure after it leaves a name without an identity, which `names()` skips and
        // `removeAll()` clears.
        try secrets.set(nil, for: recordKey(for: name))
        var names = try storedNames()
        if let index = names.firstIndex(of: name) {
            names.remove(at: index)
            try saveNames(names)
        }
    }

    /// The names that hold an identity, in ascending order.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's
    ///   error.
    public func names() throws -> [String] {
        try storedNames().filter { try secrets.data(for: recordKey(for: $0)) != nil }
    }

    /// Removes every identity in this store's namespace and the list of their names.
    ///
    /// It's what an app's data wipe runs for this store. If it fails part way, calling it again finishes the job.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the list of names can't be read, or the secret store's
    ///   error.
    public func removeAll() throws {
        for name in try storedNames() {
            try secrets.set(nil, for: recordKey(for: name))
        }
        try secrets.set(nil, for: namespace)
    }

    // MARK: - Layout

    private func recordKey(for name: String) -> String {
        "\(namespace).\(name)"
    }

    /// Writes the name before the identity: a failure in between leaves a name without an identity, never an
    /// identity that `removeAll()` can't find.
    private func store(_ identity: Identity, named name: String) throws {
        var names = try storedNames()
        if !names.contains(name) {
            names.append(name)
            try saveNames(names)
        }
        try secrets.set(IdentityRecord.encode(identity), for: recordKey(for: name))
    }

    private func storedNames() throws -> [String] {
        guard let data = try secrets.data(for: namespace) else { return [] }
        guard let names = try? JSONDecoder().decode([String].self, from: data) else {
            throw IdentityError.malformedStoredData
        }
        return names
    }

    private func saveNames(_ names: [String]) throws {
        if names.isEmpty {
            try secrets.set(nil, for: namespace)
        } else {
            try secrets.set(JSONEncoder().encode(names.sorted()), for: namespace)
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
