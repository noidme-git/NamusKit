import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// What a ``KeyRing`` writes: each key by its redacted secret key, `<namespace>/<name>`, and never the key itself.
extension LogCoverageTests {
    /// The token a name in the ring's namespace logs as.
    func token(_ name: String, in namespace: String) -> String {
        token("\(namespace)/\(name)")
    }

    // MARK: Loading, making and saving

    @Test func aRingLogsWhatItLoadsMakesSavesAndRemoves() async throws {
        let ring = makeRing()
        _ = try await ring.load(named: "alice")
        let made = try await ring.loadOrCreate(named: "alice")
        _ = try await ring.loadOrCreate(named: "alice")
        let work = try await ring.create(named: "alice-work")
        try await ring.save(work, named: "alice-backup")
        _ = try await ring.names()
        try await ring.remove(named: "alice-backup")
        try await ring.removeAll()

        let category = "identity.key-ring"
        expectEntry(.debug, category, "No key under \(token("alice", in: "identities"))")
        expectEntry(.info, category, "Made a key under \(token("alice", in: "identities"))")
        expectEntry(.debug, category, "Loaded the key under \(token("alice", in: "identities"))")
        expectEntry(.info, category, "Made a key under \(token("alice-work", in: "identities"))")
        expectEntry(.info, category, "Saved a key under \(token("alice-backup", in: "identities"))")
        expectEntry(.debug, category, "Listed 3 names in \(token("identities"))")
        expectEntry(.info, category, "Removed the key under \(token("alice-backup", in: "identities")), if it held one")
        expectEntry(.info, category, "Removed every key in \(token("identities")): 2")
        expectNothingPersonal(revealing: [made, work])
    }

    @Test func aRingOfSigningKeysLogsNoKey() async throws {
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "install-keys", log: log)
        let made = try await ring.loadOrCreate(named: "alice")
        let rotation = try await ring.rotate(named: "alice", keepingPreviousAs: "alice-previous")
        expectEntry(.info, "identity.key-ring", "Made a key under \(token("alice", in: "install-keys"))")
        expectEntry(.info, "identity.key-ring", """
            Rotated the key under \(token("alice", in: "install-keys")), keeping the previous under \
            \(token("alice-previous", in: "install-keys"))
            """)
        expectNothingPersonal(signingKeys: [made, rotation.current])
    }

    @Test func aRingLogsWhenAnotherProcessStoredItsOwnKeyFirst() async throws {
        let theirs = try knownIdentity()
        secrets.writeFromAnotherProcess(Data([1]) + theirs.storedBytes, afterNextWriteTo: "identities/alice")
        let held = try await makeRing().loadOrCreate(named: "alice")
        #expect(held.publicIdentity == theirs.publicIdentity)
        expectEntry(
            .warning,
            "identity.key-ring",
            "Another process stored a key under \(token("alice", in: "identities")) at the same moment: using its one"
        )
        expectNothingPersonal(revealing: [theirs])
    }

    @Test func aRingLogsWhenTheSecretStoreDidNotKeepANewKey() async throws {
        secrets.forgetNextWrite(to: "identities/alice")
        await #expect(throws: IdentityError.notSaved) { try await makeRing().loadOrCreate(named: "alice") }
        expectEntry(
            .error,
            "identity.key-ring",
            "Couldn't load or create the key under \(token("alice", in: "identities")): IdentityError.notSaved"
        )
        expectNothingPersonal()
    }

    @Test func aRingLogsNamesThatHoldNoKeyAndAListItCannotRead() async throws {
        let ring = makeRing()
        let kept = try await ring.create(named: "alice")
        try secrets.remove("identities/alice")
        _ = try await ring.names()
        expectEntry(.debug, "identity.key-ring", "Skipped 1 listed names that hold no key in \(token("identities"))")
        expectEntry(.debug, "identity.key-ring", "Listed 0 names in \(token("identities"))")

        try secrets.save(Data("alice".utf8), to: "identities")
        try await ring.remove(named: "alice")
        expectEntry(
            .warning,
            "identity.key-ring",
            "Left the unreadable list of names in \(token("identities")) as it is, for removing every key to clear"
        )
        expectNothingPersonal(revealing: [kept])
    }

    // MARK: Rotating

    @Test func aRotationLogsBothNamesAndFinishingOneThatStoppedPartWay() async throws {
        let ring = makeRing()
        _ = try await ring.create(named: "alice")
        let first = try await ring.rotate(named: "alice", keepingPreviousAs: "alice-previous")
        secrets.refusedKeys = ["identities/alice"]
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await ring.rotate(named: "alice", keepingPreviousAs: "alice-older")
        }
        secrets.refusedKeys = []
        let second = try await ring.rotate(named: "alice", keepingPreviousAs: "alice-older")

        let category = "identity.key-ring"
        expectEntry(.info, category, """
            Rotated the key under \(token("alice", in: "identities")), keeping the previous under \
            \(token("alice-previous", in: "identities"))
            """)
        expectEntry(
            .error,
            category,
            "Couldn't rotate the key under \(token("alice", in: "identities")): TestSecretStore.Unavailable"
        )
        expectEntry(
            .warning,
            category,
            "Found the previous key already kept under \(token("alice-older", in: "identities")): finishing a"
        )
        expectNothingPersonal(revealing: [first.previous, first.current, second.current])
    }

    // MARK: Failures

    @Test func aRequestTheRingTurnsDownIsAWarning() async throws {
        let ring = makeRing()
        let kept = try await ring.create(named: "alice")
        await #expect(throws: IdentityError.alreadyExists) { try await ring.create(named: "alice") }
        await #expect(throws: IdentityError.notFound) {
            try await ring.rotate(named: "alice-missing", keepingPreviousAs: "alice-previous")
        }

        let category = "identity.key-ring"
        expectEntry(
            .warning,
            category,
            "Couldn't create the key under \(token("alice", in: "identities")): IdentityError.alreadyExists"
        )
        expectEntry(
            .warning,
            category,
            "Couldn't rotate the key under \(token("alice-missing", in: "identities")): IdentityError.notFound"
        )
        expectNothingPersonal(revealing: [kept])
    }

    @Test func aFailureIsAnError() async throws {
        let ring = makeRing()
        secrets.isLocked = true
        await #expect(throws: TestSecretStore.Unavailable()) { try await ring.load(named: "alice") }
        await #expect(throws: TestSecretStore.Unavailable()) { try await ring.loadOrCreate(named: "alice") }
        await #expect(throws: TestSecretStore.Unavailable()) { try await ring.names() }
        await #expect(throws: TestSecretStore.Unavailable()) { try await ring.save(Identity(), named: "alice") }
        secrets.isLocked = false
        try secrets.save(Data([9]), to: "identities/alice")
        await #expect(throws: IdentityError.unsupportedVersion) { try await ring.load(named: "alice") }
        try secrets.save(Data("alice".utf8), to: "identities")
        await #expect(throws: IdentityError.malformedStoredData) { try await ring.removeAll() }

        let category = "identity.key-ring"
        let unavailable = "TestSecretStore.Unavailable"
        let alice = token("alice", in: "identities")
        expectEntry(.error, category, "Couldn't load the key under \(alice): \(unavailable)")
        expectEntry(.error, category, "Couldn't load or create the key under \(alice): \(unavailable)")
        expectEntry(.error, category, "Couldn't list the names in \(token("identities")): \(unavailable)")
        expectEntry(.error, category, "Couldn't save the key under \(alice): \(unavailable)")
        expectEntry(.error, category, "Couldn't load the key under \(alice): IdentityError.unsupportedVersion")
        expectEntry(
            .error,
            category,
            "Couldn't remove every key in \(token("identities")): IdentityError.malformedStoredData"
        )
        expectNothingPersonal()
    }

    @Test func anIdentityStoreWritesThroughItsRing() async throws {
        let store = IdentityStore(secrets: secrets, log: log)
        let made = try await store.loadOrCreate(named: "alice")
        expectEntry(.info, "identity.key-ring", "Made a key under \(token("alice", in: "identities"))")
        expectNothingPersonal(revealing: [made])
    }
}
