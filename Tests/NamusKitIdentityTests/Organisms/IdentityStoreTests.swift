import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

struct IdentityStoreTests {
    let secrets = TestSecretStore()
    let store: IdentityStore

    init() {
        store = IdentityStore(secrets: secrets)
    }

    /// The record the store writes for ``knownIdentity()``: the version, the seed, then the agreement key.
    var knownRecord: Data {
        get throws {
            try Data([1]) + Data(hex: Vectors.rfc8032Test1.seed) + Data(hex: Vectors.alicePrivateKey)
        }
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
        #expect(secrets.storedKeys == ["identities", "identities/main"])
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

    @Test("Load or create returns the identity another process stored at the same moment")
    func loadOrCreateReturnsTheStoredIdentity() async throws {
        secrets.writeFromAnotherProcess(try knownRecord, afterNextWriteTo: "identities/main")
        let identity = try await store.loadOrCreate(named: "main")
        expectSameKeys(identity, try knownIdentity())
    }

    @Test("Create returns the identity another process stored at the same moment")
    func createReturnsTheStoredIdentity() async throws {
        secrets.writeFromAnotherProcess(try knownRecord, afterNextWriteTo: "identities/main")
        let identity = try await store.create(named: "main")
        expectSameKeys(identity, try knownIdentity())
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

    @Test("It stores the version, the seed and the agreement key under namespace/name, and a JSON list of names",
          .tags(.knownAnswer))
    func storedLayout() async throws {
        try await store.save(knownIdentity(), named: "main")
        #expect(try secrets.load("identities/main") == knownRecord)
        #expect(try secrets.load("identities") == Data(#"["main"]"#.utf8))
    }

    // MARK: Removing, names and namespaces

    @Test("Removing deletes the identity and its name, and removing again does nothing")
    func removeDeletesTheIdentity() async throws {
        _ = try await store.create(named: "main")
        _ = try await store.create(named: "work")
        try await store.remove(named: "main")
        #expect(try await store.load(named: "main") == nil)
        #expect(try await store.names() == ["work"])
        try await store.remove(named: "main")
        #expect(secrets.storedKeys == ["identities", "identities/work"])
    }

    @Test("Removing the last identity leaves nothing behind")
    func removingTheLastIdentityLeavesNothing() async throws {
        _ = try await store.create(named: "main")
        try await store.remove(named: "main")
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Names come sorted and skip a name whose identity is gone")
    func namesAreSortedAndSkipMissingIdentities() async throws {
        for name in ["work", "main", "family"] {
            _ = try await store.create(named: name)
        }
        #expect(try await store.names() == ["family", "main", "work"])
        try secrets.remove("identities/main")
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
        try secrets.save(Data(#"["main"]"#.utf8), to: "identities")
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
        #expect(secrets.storedKeys == ["identities", "identities/main"])
    }

    @Test("An identity named like another store's namespace leaves that store alone")
    func namespacesNeverShareAKey() async throws {
        let other = IdentityStore(secrets: secrets, namespace: "identities.work")
        let otherIdentity = try await other.create(named: "main")
        _ = try await store.create(named: "work")
        try await store.removeAll()
        expectSameKeys(try #require(try await other.load(named: "main")), otherIdentity)
        #expect(try await other.names() == ["main"])
        #expect(secrets.storedKeys == ["identities.work", "identities.work/main"])
    }

    // MARK: Data wipe

    @Test("Its wipe step removes every identity, in the phase after the steps that may still need the keys")
    func wipeStepRemovesEveryIdentity() async throws {
        for name in ["work", "main"] {
            _ = try await store.create(named: name)
        }
        var registry = Registry()
        store.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        #expect(steps.map(\.id) == ["identities:identities"])
        #expect(steps.map(\.phase) == [.finish])

        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        #expect(report.isComplete)
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Stores in two namespaces add two wipe steps")
    func twoNamespacesAddTwoWipeSteps() {
        var registry = Registry()
        store.register(into: &registry)
        IdentityStore(secrets: secrets, namespace: "work-identities").register(into: &registry)
        let ids = registry.entries(of: DataWipe.Step.self).map(\.id)
        #expect(ids == ["identities:identities", "identities:work-identities"])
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
