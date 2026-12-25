import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// A ring keeps keys of one type under names in its namespace: identities and signing keys alike.
@Suite(.timeLimit(.minutes(1)))
struct KeyRingTests {
    /// Lists every key it holds, so a test can check a ring keeps nothing there but its list of names and its keys.
    let secrets = TestSecretStore()

    func identities(namespace: String = "identities") -> KeyRing<Identity> {
        KeyRing(secrets: secrets, namespace: namespace)
    }

    func signingKeys(namespace: String = "install-keys") -> KeyRing<SigningKey> {
        KeyRing(secrets: secrets, namespace: namespace)
    }

    // MARK: Loading and creating

    @Test("Loading a name that holds no key gives nil")
    func loadingNothingGivesNil() async throws {
        #expect(try await identities().load(named: "main") == nil)
        #expect(try await signingKeys().load(named: "main") == nil)
    }

    @Test("A created identity loads back with the same keys")
    func createdIdentityLoadsBack() async throws {
        let ring = identities()
        let created = try await ring.create(named: "main")
        expectSameKeys(try #require(try await ring.load(named: "main")), created)
    }

    @Test("A created signing key loads back as the same key")
    func createdSigningKeyLoadsBack() async throws {
        let ring = signingKeys()
        let created = try await ring.create(named: "main")
        let loaded = try #require(try await ring.load(named: "main"))
        #expect(loaded.verifyingKey == created.verifyingKey)
    }

    @Test("Load or create makes a key once, then loads it")
    func loadOrCreateMakesOneKey() async throws {
        let ring = signingKeys()
        let first = try await ring.loadOrCreate(named: "main")
        let second = try await ring.loadOrCreate(named: "main")
        #expect(second.verifyingKey == first.verifyingKey)
        #expect(try await ring.names() == ["main"])
        #expect(secrets.storedKeys == ["install-keys", "install-keys/main"])
    }

    @Test("Create refuses a name that holds a key, and keeps that key")
    func createRefusesAnExistingName() async throws {
        let ring = signingKeys()
        let original = try await ring.create(named: "main")
        await #expect(throws: IdentityError.alreadyExists) {
            try await ring.create(named: "main")
        }
        #expect(try await ring.load(named: "main")?.verifyingKey == original.verifyingKey)
    }

    @Test("Saving imports a key and replaces the key stored under the name")
    func saveImportsAndReplaces() async throws {
        let ring = identities()
        _ = try await ring.create(named: "main")
        let imported = try knownIdentity()
        try await ring.save(imported, named: "main")
        expectSameKeys(try #require(try await ring.load(named: "main")), imported)
        #expect(try await ring.names() == ["main"])
    }

    @Test("It stores the format byte, then the key's stored bytes, under namespace/name, and a JSON list of names",
          .tags(.knownAnswer))
    func storedLayout() async throws {
        try await identities().save(knownIdentity(), named: "main")
        let seed = try Data(hex: Vectors.rfc8032Test1.seed)
        try await signingKeys().save(SigningKey(rawRepresentation: seed), named: "push")
        #expect(try secrets.load("identities/main") == Data(hex: StoredKeyTests.pinnedIdentityRecord))
        #expect(try secrets.load("identities") == Data(#"["main"]"#.utf8))
        #expect(try secrets.load("install-keys/push") == Data([1]) + seed)
        #expect(try secrets.load("install-keys") == Data(#"["push"]"#.utf8))
    }

    @Test("An identity the identity store of earlier versions kept opens from the ring with the same keys",
          .tags(.knownAnswer))
    func identityStoreRecordOpens() async throws {
        try secrets.save(Data(hex: StoredKeyTests.pinnedIdentityRecord), to: "identities/main")
        try secrets.save(Data(#"["main"]"#.utf8), to: "identities")
        let ring = identities()
        expectSameKeys(try #require(try await ring.load(named: "main")), try knownIdentity())
        #expect(try await ring.names() == ["main"])
    }

    // MARK: Rotating

    @Test("Rotating keeps the previous key under the second name and stores a new one")
    func rotateKeepsThePreviousKey() async throws {
        let ring = signingKeys()
        let original = try await ring.create(named: "main")
        let rotation = try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        #expect(rotation.previous.verifyingKey == original.verifyingKey)
        #expect(rotation.current.verifyingKey != original.verifyingKey)
        #expect(try await ring.load(named: "main")?.verifyingKey == rotation.current.verifyingKey)
        #expect(try await ring.load(named: "previous")?.verifyingKey == original.verifyingKey)
        #expect(try await ring.names() == ["main", "previous"])
    }

    @Test("Rotating a name that holds no key throws and stores nothing")
    func rotateNeedsAKey() async {
        await #expect(throws: IdentityError.notFound) {
            try await signingKeys().rotate(named: "main", keepingPreviousAs: "previous")
        }
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Rotating refuses to replace another key kept under the second name")
    func rotateKeepsAnotherKeyUnderTheSecondName() async throws {
        let ring = signingKeys()
        let original = try await ring.create(named: "main")
        let older = try await ring.create(named: "previous")
        await #expect(throws: IdentityError.alreadyExists) {
            try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        }
        #expect(try await ring.load(named: "main")?.verifyingKey == original.verifyingKey)
        #expect(try await ring.load(named: "previous")?.verifyingKey == older.verifyingKey)
    }

    @Test("Rotating again into the second name of a finished rotation refuses, and keeps the first previous key")
    func secondRotationIntoTheSameNameKeepsTheFirstPreviousKey() async throws {
        let ring = identities()
        let original = try await ring.create(named: "main")
        _ = try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        await #expect(throws: IdentityError.alreadyExists) {
            try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        }
        expectSameKeys(try #require(try await ring.load(named: "previous")), original)
    }

    // MARK: Removing, names and namespaces

    @Test("Removing deletes the key and its name, and removing again does nothing")
    func removeDeletesTheKey() async throws {
        let ring = signingKeys()
        _ = try await ring.create(named: "main")
        _ = try await ring.create(named: "work")
        try await ring.remove(named: "main")
        #expect(try await ring.load(named: "main") == nil)
        #expect(try await ring.names() == ["work"])
        try await ring.remove(named: "main")
        #expect(secrets.storedKeys == ["install-keys", "install-keys/work"])
    }

    @Test("Removing the last key leaves nothing in the secret store")
    func removingTheLastKeyLeavesNothing() async throws {
        let ring = identities()
        _ = try await ring.create(named: "main")
        try await ring.remove(named: "main")
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Names come sorted and skip a name whose key is gone")
    func namesAreSortedAndSkipMissingKeys() async throws {
        let ring = identities()
        for name in ["work", "main", "family"] {
            _ = try await ring.create(named: name)
        }
        #expect(try await ring.names() == ["family", "main", "work"])
        try secrets.remove("identities/main")
        #expect(try await ring.names() == ["family", "work"])
    }

    @Test("Remove all removes every key and the list of names, and can run again")
    func removeAllRemovesEverything() async throws {
        let ring = signingKeys()
        for name in ["work", "main"] {
            _ = try await ring.create(named: name)
        }
        try await ring.removeAll()
        #expect(try await ring.names().isEmpty)
        #expect(secrets.storedKeys.isEmpty)
        try await ring.removeAll()
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Remove all clears a listed name whose key was never written")
    func removeAllClearsANameThatHoldsNoKey() async throws {
        try secrets.save(Data(#"["main"]"#.utf8), to: "identities")
        try await identities().removeAll()
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Rings of two key types in one secret store keep their keys apart")
    func keyTypesKeepTheirKeysApart() async throws {
        let people = identities()
        let installs = signingKeys()
        let person = try await people.create(named: "main")
        _ = try await installs.create(named: "main")
        try await installs.removeAll()
        expectSameKeys(try #require(try await people.load(named: "main")), person)
        #expect(try await installs.load(named: "main") == nil)
        #expect(secrets.storedKeys == ["identities", "identities/main"])
    }

    @Test("A key named like another ring's namespace leaves that ring alone")
    func namespacesNeverShareAKey() async throws {
        let ring = identities()
        let other = identities(namespace: "identities.work")
        let otherIdentity = try await other.create(named: "main")
        _ = try await ring.create(named: "work")
        try await ring.removeAll()
        expectSameKeys(try #require(try await other.load(named: "main")), otherIdentity)
        #expect(try await other.names() == ["main"])
        #expect(secrets.storedKeys == ["identities.work", "identities.work/main"])
    }

    // MARK: Concurrency

    @Test("Many tasks loading or creating at once get one key")
    func concurrentLoadOrCreateMakesOneKey() async throws {
        let ring = signingKeys()
        let keys = try await withThrowingTaskGroup(of: VerifyingKey.self) { group in
            for _ in 0 ..< 20 {
                group.addTask { try await ring.loadOrCreate(named: "main").verifyingKey }
            }
            return try await group.reduce(into: Set<VerifyingKey>()) { $0.insert($1) }
        }
        #expect(keys.count == 1)
    }

    // MARK: Programmer errors

    #if os(macOS)
    @Test("A namespace with a slash stops the process")
    func namespaceWithASlashTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = KeyRing<SigningKey>(secrets: InMemorySecretStore(), namespace: "keys/work")
        }
    }

    @Test("An empty namespace stops the process")
    func emptyNamespaceTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = KeyRing<SigningKey>(secrets: InMemorySecretStore(), namespace: "")
        }
    }

    @Test("Rotating a key into its own name stops the process")
    func rotatingIntoTheSameNameTraps() async {
        await #expect(processExitsWith: .failure) {
            let ring = KeyRing<SigningKey>(secrets: InMemorySecretStore(), namespace: "keys")
            _ = try await ring.create(named: "main")
            _ = try await ring.rotate(named: "main", keepingPreviousAs: "main")
        }
    }
    #endif
}
