import NamusKitCore

/// Keeps identities in a secret store, each under a name an app picks: a ``KeyRing`` of identities, under its earlier
/// name.
///
/// Use `KeyRing<Identity>` instead, with the namespace this store used, `"identities"` by default. It reads the
/// identities this store kept, as they are, and takes the same calls:
///
/// ```swift
/// let identities = KeyRing<Identity>(secrets: keychain, namespace: "identities")
/// registry.add(identities.wipeStep())
/// ```
///
/// The ring's wipe step is named `keys:<namespace>` where this store's was `identities:<namespace>`. A wipe that was
/// left pending under the earlier name runs only the steps it lists, so for one version an app also adds
/// `DataWipe.Step("identities:<namespace>", phase: .finish) { try await identities.removeAll() }`.
@available(*, deprecated, message: "Use KeyRing<Identity>, with the namespace this store used.")
public struct IdentityStore: Sendable {
    private let ring: KeyRing<Identity>
    private let namespace: String

    /// Creates a store that keeps identities in `secrets`.
    ///
    /// - Parameters:
    ///   - secrets: Where the keys are kept, such as the keychain.
    ///   - namespace: The secret key of the store's list of names and the start of every identity's key. It must not
    ///     be empty or contain a slash. `"identities"` by default.
    ///   - log: Where the store's ``KeyRing`` writes, under "identity.key-ring".
    public init(secrets: any SecretStore, namespace: String = "identities", log: Log = .disabled) {
        ring = KeyRing(secrets: secrets, namespace: namespace, log: log)
        self.namespace = namespace
    }

    /// The identity stored under `name`, or nil if there's none, as ``KeyRing/load(named:)`` gives it.
    public func load(named name: String) async throws -> Identity? {
        try await ring.load(named: name)
    }

    /// The identity stored under `name`, made and stored first if there's none, as ``KeyRing/loadOrCreate(named:)``
    /// gives it.
    public func loadOrCreate(named name: String) async throws -> Identity {
        try await ring.loadOrCreate(named: name)
    }

    /// Makes a new identity and stores it under `name`, as ``KeyRing/create(named:)`` does.
    public func create(named name: String) async throws -> Identity {
        try await ring.create(named: name)
    }

    /// Stores `identity` under `name`, replacing any identity stored there, as ``KeyRing/save(_:named:)`` does.
    public func save(_ identity: Identity, named name: String) async throws {
        try await ring.save(identity, named: name)
    }

    /// Replaces the identity stored under `name` with a new one, and keeps the previous identity under `previousName`,
    /// as ``KeyRing/rotate(named:keepingPreviousAs:)`` does.
    public func rotate(
        named name: String,
        keepingPreviousAs previousName: String
    ) async throws -> (previous: Identity, current: Identity) {
        try await ring.rotate(named: name, keepingPreviousAs: previousName)
    }

    /// Removes the identity stored under `name`, as ``KeyRing/remove(named:)`` does.
    public func remove(named name: String) async throws {
        try await ring.remove(named: name)
    }

    /// The names that hold an identity, in ascending order, as ``KeyRing/names()`` gives them.
    public func names() async throws -> [String] {
        try await ring.names()
    }

    /// Removes every identity in this store's namespace and the list of their names, as ``KeyRing/removeAll()`` does.
    public func removeAll() async throws {
        try await ring.removeAll()
    }

    /// Adds a step to `registry` that runs ``removeAll()`` when the app wipes its data: `identities:` followed by the
    /// store's namespace, in the wipe's `finish` phase.
    public func register(into registry: inout Registry) {
        let ring = ring
        registry.add(DataWipe.Step("identities:\(namespace)", phase: .finish) { try await ring.removeAll() })
    }
}
