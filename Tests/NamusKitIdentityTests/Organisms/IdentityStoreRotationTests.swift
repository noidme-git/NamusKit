import Foundation
import NamusKitIdentity
import Testing

/// Rotation replaces an identity and keeps the previous one, and no failure part way loses it.
struct IdentityStoreRotationTests {
    let secrets = TestSecretStore()
    let store: IdentityStore

    init() {
        store = IdentityStore(secrets: secrets)
    }

    @Test("Rotating keeps the previous identity under the second name and stores a new one")
    func rotateKeepsThePreviousIdentity() async throws {
        let original = try await store.create(named: "main")
        let rotation = try await store.rotate(named: "main", keepingPreviousAs: "previous")
        expectSameKeys(rotation.previous, original)
        #expect(rotation.current.fingerprint != original.fingerprint)
        expectSameKeys(try #require(try await store.load(named: "main")), rotation.current)
        expectSameKeys(try #require(try await store.load(named: "previous")), original)
        #expect(try await store.names() == ["main", "previous"])
    }

    @Test("Rotating a name that holds no identity throws and stores nothing")
    func rotateNeedsAnIdentity() async {
        await #expect(throws: IdentityError.notFound) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("Rotating refuses to replace another identity kept under the second name")
    func rotateKeepsAnotherIdentityUnderTheSecondName() async throws {
        let original = try await store.create(named: "main")
        let older = try await store.create(named: "previous")
        await #expect(throws: IdentityError.alreadyExists) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        expectSameKeys(try #require(try await store.load(named: "main")), original)
        expectSameKeys(try #require(try await store.load(named: "previous")), older)
    }

    @Test("Rotating again after a finished rotation keeps the first previous identity")
    func secondRotationKeepsTheFirstPreviousIdentity() async throws {
        let original = try await store.create(named: "main")
        _ = try await store.rotate(named: "main", keepingPreviousAs: "previous")
        await #expect(throws: IdentityError.alreadyExists) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        expectSameKeys(try #require(try await store.load(named: "previous")), original)
    }

    @Test("A rotation stopped after keeping the previous identity loses nothing, and finishes when called again")
    func interruptedRotationFinishes() async throws {
        let original = try await store.create(named: "main")
        secrets.refusedKeys = ["identities/main"]
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        expectSameKeys(try #require(try await store.load(named: "main")), original)
        expectSameKeys(try #require(try await store.load(named: "previous")), original)

        secrets.refusedKeys = []
        let rotation = try await store.rotate(named: "main", keepingPreviousAs: "previous")
        expectSameKeys(rotation.previous, original)
        expectSameKeys(try #require(try await store.load(named: "main")), rotation.current)
        expectSameKeys(try #require(try await store.load(named: "previous")), original)
    }

    @Test("A rotation whose writes are refused keeps the identity it would have replaced")
    func refusedRotationKeepsTheIdentity() async throws {
        let original = try await store.create(named: "main")
        secrets.refusesWrites = true
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.rotate(named: "main", keepingPreviousAs: "previous")
        }
        secrets.refusesWrites = false
        expectSameKeys(try #require(try await store.load(named: "main")), original)
        #expect(try await store.load(named: "previous") == nil)
    }

    #if os(macOS)
    @Test("Rotating an identity into its own name stops the process")
    func rotatingIntoTheSameNameTraps() async {
        await #expect(processExitsWith: .failure) {
            let store = IdentityStore(secrets: TestSecretStore())
            _ = try await store.create(named: "main")
            _ = try await store.rotate(named: "main", keepingPreviousAs: "main")
        }
    }
    #endif
}
