import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import Testing

/// Bytes stored where a key should be, why the ring can't read them, and what it throws.
struct UnreadableRecord: Sendable, CustomTestStringConvertible {
    let reason: String
    let bytes: Data
    let error: IdentityError

    var testDescription: String { reason }
}

/// A key type with a format byte of its own, to show the ring writes and checks the key type's byte.
private struct NumberedKey: StoredKey {
    static let storedFormat: UInt8 = 7
    let storedBytes: Data

    static func generate() -> NumberedKey {
        NumberedKey(bytes: Data((0 ..< 16).map { _ in UInt8.random(in: .min ... .max) }))
    }

    init(bytes: Data) {
        storedBytes = bytes
    }

    init(storedBytes: Data) throws(IdentityError) {
        guard storedBytes.count == 16 else { throw .malformedStoredData }
        self.storedBytes = storedBytes
    }
}

/// A store that can't be read or refuses a write never costs a key, nor does a rotation it stops part way; a save that
/// doesn't read back fails; a list of names it can't read fails only the calls that need it; and a stored key opens
/// only in its own format.
@Suite(.timeLimit(.minutes(1)))
struct KeyRingLockedTests {
    // MARK: A store that can't be read

    @Test("A locked secret store makes every call throw and nothing get written")
    func lockedStoreWritesNothing() async throws {
        let secrets = FaultInjectingSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        secrets.fail(with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await ring.load(named: "main") }
        await #expect(throws: CoreError.deviceLocked) { try await ring.loadOrCreate(named: "main") }
        await #expect(throws: CoreError.deviceLocked) { try await ring.create(named: "main") }
        await #expect(throws: CoreError.deviceLocked) { try await ring.names() }
        secrets.stopFailing()
        #expect(try await ring.names().isEmpty)
        #expect(secrets.callCount(of: .save) == 0)
    }

    @Test("A read that fails isn't taken for no key: load or create makes none while only reads fail")
    func failedReadCreatesNothing() async throws {
        let secrets = FaultInjectingSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        secrets.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await ring.loadOrCreate(named: "main") }
        await #expect(throws: CoreError.deviceLocked) { try await ring.create(named: "main") }
        #expect(secrets.callCount(of: .save) == 0)
    }

    @Test("A key outlasts a locked secret store")
    func keyOutlastsALockedStore() async throws {
        let secrets = FaultInjectingSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let original = try await ring.loadOrCreate(named: "main")
        secrets.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await ring.loadOrCreate(named: "main") }
        await #expect(throws: CoreError.deviceLocked) { try await ring.removeAll() }
        secrets.stopFailing()
        expectSameKeys(try await ring.loadOrCreate(named: "main"), original)
    }

    @Test("A save the secret store refuses throws and keeps the key stored before")
    func refusedSaveKeepsTheKey() async throws {
        let secrets = FaultInjectingSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        let original = try await ring.create(named: "main")
        secrets.fail([.save], with: CoreError.outOfSpace)
        await #expect(throws: CoreError.outOfSpace) { try await ring.save(SigningKey(), named: "main") }
        await #expect(throws: CoreError.outOfSpace) {
            try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        }
        secrets.stopFailing()
        #expect(try await ring.load(named: "main")?.verifyingKey == original.verifyingKey)
        #expect(try await ring.load(named: "previous") == nil)
    }

    @Test("A create whose writes the secret store refuses throws and leaves no key")
    func refusedCreateLeavesNoKey() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        secrets.refusesWrites = true
        await #expect(throws: TestSecretStore.Unavailable()) { try await ring.create(named: "main") }
        secrets.refusesWrites = false
        #expect(try await ring.load(named: "main") == nil)
    }

    @Test("A rotation stopped after keeping the previous key loses nothing, and finishes when called again")
    func stoppedRotationLosesNothingAndFinishesWhenCalledAgain() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let original = try await ring.create(named: "main")
        secrets.refusedKeys = ["identities/main"]
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        }
        expectSameKeys(try #require(try await ring.load(named: "main")), original)
        expectSameKeys(try #require(try await ring.load(named: "previous")), original)

        secrets.refusedKeys = []
        let rotation = try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        expectSameKeys(rotation.previous, original)
        expectSameKeys(try #require(try await ring.load(named: "main")), rotation.current)
        expectSameKeys(try #require(try await ring.load(named: "previous")), original)
    }

    // MARK: Every save is read back

    @Test("A save that reads back nothing fails, and leaves no key")
    func saveThatIsNotKeptFails() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        secrets.forgetNextWrite(to: "keys/main")
        await #expect(throws: IdentityError.notSaved) { try await ring.save(SigningKey(), named: "main") }
        #expect(try await ring.load(named: "main") == nil)
    }

    @Test("A save that reads back another key fails")
    func saveThatReadsBackAnotherKeyFails() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        let theirs = Data([1]) + (try Data(hex: Vectors.rfc8032Test2.seed))
        secrets.writeFromAnotherProcess(theirs, afterNextWriteTo: "keys/main")
        await #expect(throws: IdentityError.notSaved) {
            try await ring.save(SigningKey(rawRepresentation: Data(hex: Vectors.rfc8032Test1.seed)), named: "main")
        }
    }

    @Test("A new key the secret store doesn't keep fails to be made, instead of being handed out unstored")
    func newKeyThatIsNotKeptFails() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        secrets.forgetNextWrite(to: "identities/main")
        await #expect(throws: IdentityError.notSaved) { try await ring.loadOrCreate(named: "main") }
        secrets.forgetNextWrite(to: "identities/main")
        await #expect(throws: IdentityError.notSaved) { try await ring.create(named: "main") }
        #expect(try await ring.load(named: "main") == nil)
    }

    /// A list of names the store lost, or another process's list written over it, would leave the key out of what
    /// `names()` and a data wipe find.
    @Test("A new key whose name the list doesn't keep fails to be made, and no key is written", arguments: [
        nil, Data(#"["other"]"#.utf8)
    ])
    func newKeyWhoseNameIsNotListedFails(listAfterTheWrite: Data?) async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        if let listAfterTheWrite {
            secrets.writeFromAnotherProcess(listAfterTheWrite, afterNextWriteTo: "keys")
        } else {
            secrets.forgetNextWrite(to: "keys")
        }
        await #expect(throws: IdentityError.notSaved) { try await ring.create(named: "main") }
        #expect(!secrets.storedKeys.contains("keys/main"))
    }

    @Test("A list another process wrote at the same moment is kept when it names the new key too")
    func listFromAnotherProcessThatNamesTheKeyIsKept() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        secrets.writeFromAnotherProcess(Data(#"["main","other"]"#.utf8), afterNextWriteTo: "keys")
        let key = try await ring.create(named: "main")
        #expect(try await ring.load(named: "main")?.verifyingKey == key.verifyingKey)
    }

    @Test("A new key another process stored at the same moment is the one handed out")
    func newKeyRacedByAnotherProcessIsTheirs() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let theirs = try Data(hex: StoredKeyTests.pinnedIdentityRecord)
        secrets.writeFromAnotherProcess(theirs, afterNextWriteTo: "identities/main")
        expectSameKeys(try await ring.loadOrCreate(named: "main"), try knownIdentity())
    }

    @Test("A key another process created at the same moment is the one create hands out")
    func createdKeyRacedByAnotherProcessIsTheirs() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let theirs = try Data(hex: StoredKeyTests.pinnedIdentityRecord)
        secrets.writeFromAnotherProcess(theirs, afterNextWriteTo: "identities/main")
        expectSameKeys(try await ring.create(named: "main"), try knownIdentity())
    }

    @Test("A rotation whose new key doesn't read back fails, and the previous key stays kept")
    func rotationThatIsNotKeptKeepsThePreviousKey() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        let original = try await ring.create(named: "main")
        secrets.forgetNextWrite(to: "keys/main")
        await #expect(throws: IdentityError.notSaved) {
            try await ring.rotate(named: "main", keepingPreviousAs: "previous")
        }
        #expect(try await ring.load(named: "previous")?.verifyingKey == original.verifyingKey)
    }

    // MARK: A list of names it can't read

    @Test("A list of names it can't read fails only the calls that need it, and stays as it was")
    func unreadableListFailsOnlyTheCallsThatNeedIt() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let original = try await ring.create(named: "main")
        let damaged = Data("not a list".utf8)
        try secrets.save(damaged, to: "identities")
        await #expect(throws: IdentityError.malformedStoredData) { try await ring.names() }
        await #expect(throws: IdentityError.malformedStoredData) { try await ring.create(named: "work") }
        await #expect(throws: IdentityError.malformedStoredData) { try await ring.save(Identity(), named: "work") }
        expectSameKeys(try #require(try await ring.load(named: "main")), original)
        expectSameKeys(try await ring.loadOrCreate(named: "main"), original)
        #expect(try await ring.load(named: "work") == nil)
        #expect(try secrets.load("identities") == damaged)
    }

    @Test("Removing with a list of names it can't read removes the key and leaves the list")
    func removingOverAnUnreadableListRemovesTheKeyAndLeavesTheList() async throws {
        let secrets = TestSecretStore()
        let ring = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        _ = try await ring.create(named: "main")
        let damaged = Data("not a list".utf8)
        try secrets.save(damaged, to: "identities")
        try await ring.remove(named: "main")
        #expect(try await ring.load(named: "main") == nil)
        #expect(try secrets.load("identities") == damaged)
    }

    // MARK: The format byte

    @Test("It writes the key type's format byte before the key")
    func writesTheKeyTypesFormatByte() async throws {
        let secrets = InMemorySecretStore()
        let key = NumberedKey(bytes: Data(0 ..< 16))
        try await KeyRing<NumberedKey>(secrets: secrets, namespace: "numbered").save(key, named: "main")
        #expect(secrets.load("numbered/main") == Data([7]) + Data(0 ..< 16))
    }

    @Test("A stored key in another format, or in none, throws and stays as it was", arguments: [
        UnreadableRecord(reason: "empty", bytes: Data(), error: .malformedStoredData),
        UnreadableRecord(reason: "only the format byte", bytes: Data([7]), error: .malformedStoredData),
        UnreadableRecord(reason: "the right length in format 1", bytes: Data([1]) + Data(count: 16),
                         error: .unsupportedVersion),
        UnreadableRecord(reason: "a newer format", bytes: Data([8]) + Data(count: 16), error: .unsupportedVersion)
    ])
    func formatByteIsChecked(record: UnreadableRecord) async throws {
        let secrets = InMemorySecretStore()
        let ring = KeyRing<NumberedKey>(secrets: secrets, namespace: "numbered")
        secrets.save(record.bytes, to: "numbered/main")
        await #expect(throws: record.error) { try await ring.load(named: "main") }
        await #expect(throws: record.error) { try await ring.loadOrCreate(named: "main") }
        await #expect(throws: record.error) { try await ring.rotate(named: "main", keepingPreviousAs: "previous") }
        #expect(secrets.load("numbered/main") == record.bytes)
    }

    @Test("An identity stored where a signing key belongs doesn't open as one")
    func anotherKeyTypesRecordDoesNotOpen() async throws {
        let secrets = InMemorySecretStore()
        try secrets.save(Data(hex: StoredKeyTests.pinnedIdentityRecord), to: "keys/main")
        await #expect(throws: IdentityError.malformedStoredData) {
            try await KeyRing<SigningKey>(secrets: secrets, namespace: "keys").load(named: "main")
        }
    }
}
