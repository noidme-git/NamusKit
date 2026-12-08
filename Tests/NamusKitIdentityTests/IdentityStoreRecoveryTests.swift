import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// Bytes stored where an identity should be, why the store can't read them, and what it throws.
struct UnreadableRecord: Sendable, CustomTestStringConvertible {
    let reason: String
    let bytes: Data
    let error: IdentityError

    var testDescription: String { reason }
}

/// A secret store that's locked, refuses writes or holds data the store can't read never costs an identity, and never
/// blocks a data wipe.
struct IdentityStoreRecoveryTests {
    let secrets = TestSecretStore()
    let store: IdentityStore

    init() {
        store = IdentityStore(secrets: secrets)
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
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.removeAll()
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
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.removeAll()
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

    @Test("A refused write while saving keeps the identity stored before")
    func refusedSaveKeepsTheIdentity() async throws {
        let original = try await store.create(named: "main")
        secrets.refusesWrites = true
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.save(Identity(), named: "main")
        }
        secrets.refusesWrites = false
        secrets.refusedKeys = ["identities/main"]
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.save(Identity(), named: "main")
        }
        secrets.refusedKeys = []
        expectSameKeys(try #require(try await store.load(named: "main")), original)
    }

    // MARK: Data it can't read

    @Test("Stored data it can't read throws and stays as it was", arguments: [
        UnreadableRecord(reason: "empty", bytes: Data(), error: .malformedStoredData),
        UnreadableRecord(reason: "too short", bytes: Data([1]) + Data(count: 63), error: .malformedStoredData),
        UnreadableRecord(reason: "too long", bytes: Data([1]) + Data(count: 65), error: .malformedStoredData),
        UnreadableRecord(
            reason: "a newer format version",
            bytes: Data([2]) + Data(count: 64),
            error: .unsupportedVersion
        )
    ])
    func unreadableRecordStaysAsItWas(record: UnreadableRecord) async throws {
        try secrets.save(record.bytes, to: "identities/main")
        await #expect(throws: record.error) {
            try await store.load(named: "main")
        }
        await #expect(throws: record.error) {
            try await store.loadOrCreate(named: "main")
        }
        await #expect(throws: record.error) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        #expect(try secrets.load("identities/main") == record.bytes)
    }

    @Test("A list of names it can't read fails only the calls that need it, and stays as it was")
    func damagedListFailsOnlyWhatNeedsIt() async throws {
        let original = try await store.create(named: "main")
        let damaged = Data("not a list".utf8)
        try secrets.save(damaged, to: "identities")
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.names()
        }
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.create(named: "work")
        }
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.save(Identity(), named: "work")
        }
        expectSameKeys(try #require(try await store.load(named: "main")), original)
        expectSameKeys(try await store.loadOrCreate(named: "main"), original)
        #expect(try await store.load(named: "work") == nil)
        #expect(try secrets.load("identities") == damaged)
    }

    @Test("Removing with a list of names it can't read removes the identity and leaves the list")
    func removeWithADamagedList() async throws {
        _ = try await store.create(named: "main")
        let damaged = Data("not a list".utf8)
        try secrets.save(damaged, to: "identities")
        try await store.remove(named: "main")
        #expect(try await store.load(named: "main") == nil)
        #expect(try secrets.load("identities") == damaged)
    }

    @Test("Remove all clears a list it can't read, says so, and leaves a store that works")
    func removeAllFinishesWithADamagedList() async throws {
        try secrets.save(Data("not a list".utf8), to: "identities")
        await #expect(throws: IdentityError.malformedStoredData) {
            try await store.removeAll()
        }
        #expect(try secrets.load("identities") == nil)
        try await store.removeAll()
        _ = try await store.create(named: "main")
        #expect(try await store.names() == ["main"])
    }

    @Test("A data wipe over a list of names it can't read reports the failure, then finishes when run again")
    func dataWipeFinishesOverADamagedList() async throws {
        try secrets.save(Data("not a list".utf8), to: "identities")
        var registry = Registry()
        store.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        let first = await wipe.run()
        #expect(first.failures.map(\.stepID) == ["identities:identities"])
        #expect(first.failures.first?.error as? IdentityError == .malformedStoredData)
        #expect(wipe.isPending)

        let second = await wipe.run()
        #expect(second.isComplete)
        #expect(wipe.isPending == false)
        #expect(secrets.storedKeys.isEmpty)
    }

    // MARK: Programmer errors

    #if os(macOS)
    @Test("A namespace with a slash stops the process")
    func namespaceWithASlashTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = IdentityStore(secrets: TestSecretStore(), namespace: "identities/work")
        }
    }

    @Test("An empty namespace stops the process")
    func emptyNamespaceTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = IdentityStore(secrets: TestSecretStore(), namespace: "")
        }
    }
    #endif
}
