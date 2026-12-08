import Foundation
import NamusKitIdentity
import Testing

/// Bytes stored where an identity should be, why the store can't read them, and what it throws.
struct UnreadableRecord: Sendable, CustomTestStringConvertible {
    let reason: String
    let bytes: Data
    let error: IdentityError

    var testDescription: String { reason }
}

struct IdentityStoreTests {
    let secrets = TestSecretStore()
    let store: IdentityStore

    init() {
        store = IdentityStore(secrets: secrets)
    }

    // MARK: Loading and creating

    @Test("Loading a name that holds no identity gives nil")
    func loadingNothingGivesNil() async throws {
        let loaded = try await store.load(named: "main")
        #expect(loaded == nil)
    }

    @Test("A created identity loads back with the same keys")
    func createdIdentityLoadsBack() async throws {
        let created = try await store.create(named: "main")
        let loaded = try #require(try await store.load(named: "main"))
        expectSameKeys(loaded, created)
    }

    @Test("Load or create makes an identity once, then loads it")
    func loadOrCreateMakesOneIdentity() async throws {
        let first = try await store.loadOrCreate(named: "main")
        let second = try await store.loadOrCreate(named: "main")
        expectSameKeys(second, first)
        #expect(secrets.storedKeys == ["identities", "identities.main"])
    }

    @Test("Create refuses a name that holds an identity, and keeps that identity")
    func createRefusesAnExistingName() async throws {
        let original = try await store.create(named: "main")
        await #expect(throws: IdentityError.alreadyExists) {
            try await store.create(named: "main")
        }
        let loaded = try #require(try await store.load(named: "main"))
        expectSameKeys(loaded, original)
    }

    @Test("Saving imports keys and replaces the identity stored under the name")
    func saveImportsAndReplaces() async throws {
        _ = try await store.create(named: "main")
        let imported = try knownIdentity()
        try await store.save(imported, named: "main")
        let loaded = try #require(try await store.load(named: "main"))
        expectSameKeys(loaded, imported)
        #expect(try await store.names() == ["main"])
    }

    @Test("It stores the version, the seed and the agreement key, and a JSON list of names", .tags(.knownAnswer))
    func storedLayout() async throws {
        try await store.save(knownIdentity(), named: "main")
        let record = try Data([1]) + Data(hex: Vectors.rfc8032Test1.seed) + Data(hex: Vectors.alicePrivateKey)
        #expect(try secrets.data(for: "identities.main") == record)
        #expect(try secrets.data(for: "identities") == Data(#"["main"]"#.utf8))
    }

    // MARK: Rotating and removing

    @Test("Rotating replaces the identity and returns the previous one")
    func rotateReplacesTheIdentity() async throws {
        let original = try await store.create(named: "main")
        let rotation = try await store.rotate(named: "main")
        expectSameKeys(rotation.previous, original)
        #expect(rotation.current.fingerprint != original.fingerprint)
        let loaded = try #require(try await store.load(named: "main"))
        expectSameKeys(loaded, rotation.current)
        #expect(try await store.names() == ["main"])
    }

    @Test("Rotating a name that holds no identity throws and stores nothing")
    func rotateNeedsAnIdentity() async {
        await #expect(throws: IdentityError.notFound) {
            try await store.rotate(named: "main")
        }
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Removing deletes the identity and its name, and removing again does nothing")
    func removeDeletesTheIdentity() async throws {
        _ = try await store.create(named: "main")
        _ = try await store.create(named: "work")
        try await store.remove(named: "main")
        #expect(try await store.load(named: "main") == nil)
        #expect(try await store.names() == ["work"])
        try await store.remove(named: "main")
        #expect(secrets.storedKeys == ["identities", "identities.work"])
    }

    @Test("Removing the last identity leaves nothing behind")
    func removingTheLastIdentityLeavesNothing() async throws {
        _ = try await store.create(named: "main")
        try await store.remove(named: "main")
        #expect(secrets.storedKeys.isEmpty)
    }

    // MARK: Names and wiping

    @Test("Names come sorted and skip a name whose identity is gone")
    func namesAreSortedAndSkipMissingIdentities() async throws {
        for name in ["work", "main", "family"] {
            _ = try await store.create(named: name)
        }
        #expect(try await store.names() == ["family", "main", "work"])
        try secrets.set(nil, for: "identities.main")
        #expect(try await store.names() == ["family", "work"])
    }

    @Test("Remove all removes every identity and the list of names, and can run again")
    func removeAllRemovesEverything() async throws {
        for name in ["work", "main", "family"] {
            _ = try await store.create(named: name)
        }
        try await store.removeAll()
        #expect(secrets.storedKeys.isEmpty)
        #expect(try await store.names().isEmpty)
        #expect(try await store.load(named: "main") == nil)
        try await store.removeAll()
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Remove all clears a name whose identity was never written")
    func removeAllClearsANameWithoutAnIdentity() async throws {
        try secrets.set(Data(#"["main"]"#.utf8), for: "identities")
        try await store.removeAll()
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Stores in different namespaces neither see nor remove each other's identities")
    func namespacesAreSeparate() async throws {
        let other = IdentityStore(secrets: secrets, namespace: "work-identities")
        _ = try await store.create(named: "main")
        _ = try await other.create(named: "main")
        try await other.removeAll()
        #expect(try await other.load(named: "main") == nil)
        #expect(try await store.load(named: "main") != nil)
        #expect(secrets.storedKeys == ["identities", "identities.main"])
    }

    // MARK: A secret store that fails

    @Test("A locked secret store makes every call throw and nothing get written")
    func lockedSecretStoreWritesNothing() async {
        secrets.isLocked = true
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.load(named: "main")
        }
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.loadOrCreate(named: "main")
        }
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.create(named: "main")
        }
        secrets.isLocked = false
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("An identity outlasts a locked secret store")
    func identityOutlastsALockedSecretStore() async throws {
        let original = try await store.loadOrCreate(named: "main")
        secrets.isLocked = true
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.loadOrCreate(named: "main")
        }
        secrets.isLocked = false
        let reloaded = try await store.loadOrCreate(named: "main")
        expectSameKeys(reloaded, original)
    }

    @Test("A refused write throws and leaves no identity")
    func refusedWriteLeavesNoIdentity() async throws {
        secrets.refusesWrites = true
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.create(named: "main")
        }
        secrets.refusesWrites = false
        #expect(try await store.load(named: "main") == nil)
    }

    @Test("Stored data it can't read throws and stays as it was", arguments: [
        UnreadableRecord(reason: "empty", bytes: Data(), error: .malformedStoredData),
        UnreadableRecord(reason: "too short", bytes: Data([1]) + Data(count: 63), error: .malformedStoredData),
        UnreadableRecord(reason: "too long", bytes: Data([1]) + Data(count: 65), error: .malformedStoredData),
        UnreadableRecord(reason: "a newer format version", bytes: Data([2]) + Data(count: 64), error: .unsupportedVersion)
    ])
    func unreadableRecordStaysAsItWas(record: UnreadableRecord) async throws {
        try secrets.set(record.bytes, for: "identities.main")
        await #expect(throws: record.error) {
            try await store.load(named: "main")
        }
        await #expect(throws: record.error) {
            try await store.loadOrCreate(named: "main")
        }
        await #expect(throws: record.error) {
            try await store.rotate(named: "main")
        }
        #expect(try secrets.data(for: "identities.main") == record.bytes)
    }

    @Test("A list of names it can't read throws instead of being replaced")
    func unreadableNamesThrow() async throws {
        let names = Data("not a list".utf8)
        try secrets.set(names, for: "identities")
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.names()
        }
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.removeAll()
        }
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.create(named: "main")
        }
        #expect(try secrets.data(for: "identities") == names)
    }

    // MARK: Concurrency

    @Test("Many tasks loading or creating at once get one identity")
    func concurrentLoadOrCreateMakesOneIdentity() async throws {
        let store = self.store
        let fingerprints = try await withThrowingTaskGroup(of: Fingerprint.self) { group in
            for _ in 0 ..< 20 {
                group.addTask { try await store.loadOrCreate(named: "main").fingerprint }
            }
            return try await group.reduce(into: Set<Fingerprint>()) { $0.insert($1) }
        }
        #expect(fingerprints.count == 1)
    }
}
