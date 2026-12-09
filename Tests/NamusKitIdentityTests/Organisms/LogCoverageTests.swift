import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// Every operation in this kit that reads or writes, changes state, makes a decision or fails writes to the log it's
/// given: at the level docs/KITS.md sets, under its type's category, with names and fingerprints redacted and no keys.
///
/// Each test names identities with names that start with "alice", and checks that no message shows them, the
/// fingerprints or the keys. The tests drive ``IdentityStore``, so they sit with the organisms.
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let secrets = TestSecretStore()

    /// The log the store is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func makeStore() -> IdentityStore {
        IdentityStore(secrets: secrets, log: log)
    }

    // MARK: Loading, making and saving

    @Test func aStoreLogsWhatItLoadsMakesSavesAndRemoves() async throws {
        let store = makeStore()
        _ = try await store.load(named: "alice")
        let made = try await store.loadOrCreate(named: "alice")
        _ = try await store.loadOrCreate(named: "alice")
        let work = try await store.create(named: "alice-work")
        try await store.save(work, named: "alice-backup")
        _ = try await store.names()
        try await store.remove(named: "alice-backup")
        try await store.removeAll()
        var registry = Registry()
        store.register(into: &registry)

        let category = "identity.store"
        let madeToken = token(made.fingerprint.rawRepresentation)
        expectEntry(.debug, category, "No identity under \(token("alice"))")
        expectEntry(.info, category, "Made identity \(madeToken) under \(token("alice"))")
        expectEntry(.debug, category, "Loaded identity \(madeToken) under \(token("alice"))")
        let workToken = token(work.fingerprint.rawRepresentation)
        expectEntry(.info, category, "Made identity \(workToken) under \(token("alice-work"))")
        expectEntry(.info, category, "Saved identity \(workToken) under \(token("alice-backup"))")
        expectEntry(.debug, category, "Listed 3 names")
        expectEntry(.info, category, "Removed the identity under \(token("alice-backup")), if it held one")
        expectEntry(.info, category, "Removed every identity: 2")
        expectEntry(.debug, category, "Added the step that removes every identity to the registry")
        expectNothingPersonal(revealing: [made, work])
    }

    @Test func aStoreLogsWhenAnotherProcessStoredItsOwnIdentityFirst() async throws {
        let theirs = try knownIdentity()
        let record = Data([1]) + theirs.signingKey.rawRepresentation + theirs.agreementKey.rawRepresentation
        secrets.writeFromAnotherProcess(record, afterNextWriteTo: "identities/alice")
        let held = try await makeStore().loadOrCreate(named: "alice")
        #expect(held.publicIdentity == theirs.publicIdentity)
        expectEntry(
            .warning,
            "identity.store",
            "Another process stored an identity under \(token("alice")) at the same moment: using its one"
        )
        expectNothingPersonal(revealing: [theirs])
    }

    @Test func aStoreLogsWhenTheSecretStoreDidNotKeepANewIdentity() async throws {
        secrets.forgetNextWrite(to: "identities/alice")
        let made = try await makeStore().loadOrCreate(named: "alice")
        #expect(try secrets.load("identities/alice") == nil)
        expectEntry(
            .warning,
            "identity.store",
            "The secret store didn't keep the new identity under \(token("alice")): returning it as made"
        )
        expectNothingPersonal(revealing: [made])
    }

    @Test func aStoreLogsNamesThatHoldNoIdentityAndAListItCannotRead() async throws {
        let store = makeStore()
        let kept = try await store.create(named: "alice")
        try secrets.remove("identities/alice")
        _ = try await store.names()
        expectEntry(.debug, "identity.store", "Skipped 1 listed names that hold no identity")
        expectEntry(.debug, "identity.store", "Listed 0 names")

        try secrets.save(Data("alice".utf8), to: "identities")
        try await store.remove(named: "alice")
        expectEntry(
            .warning,
            "identity.store",
            "Left the unreadable list of names as it is, for removing every identity to clear"
        )
        expectNothingPersonal(revealing: [kept])
    }

    // MARK: Rotating

    @Test func aRotationLogsBothIdentitiesAndFinishingOneThatStoppedPartWay() async throws {
        let store = makeStore()
        _ = try await store.create(named: "alice")
        let first = try await store.rotate(named: "alice", keepingPreviousAs: "alice-previous")
        secrets.refusedKeys = ["identities/alice"]
        await #expect(throws: TestSecretStore.Unavailable()) {
            try await store.rotate(named: "alice", keepingPreviousAs: "alice-older")
        }
        secrets.refusedKeys = []
        let second = try await store.rotate(named: "alice", keepingPreviousAs: "alice-older")

        let category = "identity.store"
        expectEntry(.info, category, """
            Rotated the identity under \(token("alice")) from \(token(first.previous.fingerprint.rawRepresentation)) \
            to \(token(first.current.fingerprint.rawRepresentation)), keeping the previous under \
            \(token("alice-previous"))
            """)
        expectEntry(
            .error,
            category,
            "Couldn't rotate the identity under \(token("alice")): TestSecretStore.Unavailable"
        )
        expectEntry(
            .warning,
            category,
            "Found the previous identity already kept under \(token("alice-older")): finishing a rotation"
        )
        expectNothingPersonal(revealing: [first.previous, first.current, second.current])
    }

    // MARK: Failures

    @Test func aRequestTheStoreTurnsDownIsAWarning() async throws {
        let store = makeStore()
        let kept = try await store.create(named: "alice")
        await #expect(throws: IdentityError.alreadyExists) { try await store.create(named: "alice") }
        await #expect(throws: IdentityError.notFound) {
            try await store.rotate(named: "alice-missing", keepingPreviousAs: "alice-previous")
        }

        let category = "identity.store"
        expectEntry(
            .warning,
            category,
            "Couldn't create the identity under \(token("alice")): IdentityError.alreadyExists"
        )
        expectEntry(
            .warning,
            category,
            "Couldn't rotate the identity under \(token("alice-missing")): IdentityError.notFound"
        )
        expectNothingPersonal(revealing: [kept])
    }

    @Test func aFailureIsAnError() async throws {
        let store = makeStore()
        secrets.isLocked = true
        await #expect(throws: TestSecretStore.Unavailable()) { try await store.load(named: "alice") }
        await #expect(throws: TestSecretStore.Unavailable()) { try await store.loadOrCreate(named: "alice") }
        await #expect(throws: TestSecretStore.Unavailable()) { try await store.names() }
        await #expect(throws: TestSecretStore.Unavailable()) { try await store.save(Identity(), named: "alice") }
        secrets.isLocked = false
        try secrets.save(Data([9]), to: "identities/alice")
        await #expect(throws: IdentityError.unsupportedVersion) { try await store.load(named: "alice") }
        try secrets.save(Data("alice".utf8), to: "identities")
        await #expect(throws: IdentityError.malformedStoredData) { try await store.removeAll() }

        let category = "identity.store"
        let unavailable = "TestSecretStore.Unavailable"
        expectEntry(.error, category, "Couldn't load the identity under \(token("alice")): \(unavailable)")
        expectEntry(.error, category, "Couldn't load or create the identity under \(token("alice")): \(unavailable)")
        expectEntry(.error, category, "Couldn't list the names: \(unavailable)")
        expectEntry(.error, category, "Couldn't save the identity under \(token("alice")): \(unavailable)")
        expectEntry(
            .error,
            category,
            "Couldn't load the identity under \(token("alice")): IdentityError.unsupportedVersion"
        )
        expectEntry(.error, category, "Couldn't remove every identity: IdentityError.malformedStoredData")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitIdentity")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /identity(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    func token(_ identifier: String) -> String {
        redactor.redact(identifier)
    }

    func token(_ bytes: Data) -> String {
        redactor.redact(bytes)
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// name the test used, or the fingerprint, public identity or private keys of any of `identities`.
    func expectNothingPersonal(
        revealing identities: [Identity] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let hidden = ["alice"] + identities.flatMap { identity in
            [
                identity.fingerprint.hexEncodedString(),
                identity.publicIdentity.base64URLEncodedString(),
                Self.hex(identity.signingKey.rawRepresentation),
                Self.hex(identity.agreementKey.rawRepresentation)
            ]
        }
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    static func hex(_ bytes: Data) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "IdentityStore": "identity.store"
    ]

    /// The public types that don't log, and why. Sealing and opening, signing and verifying are methods on these
    /// values: pure cryptography, which throws what went wrong for its caller to log.
    static let silentTypes: [String: String] = [
        "Identity": "A value: a person's keys, which seal, open and agree on keys without side effects.",
        "PublicIdentity": "A value: the public half of an identity.",
        "SigningKey": "A value: an Ed25519 private key, which signs.",
        "VerifyingKey": "A value: an Ed25519 public key, which verifies.",
        "Signature": "A value.",
        "PrivateAgreementKey": "A value: an X25519 private key, which opens and agrees.",
        "PublicAgreementKey": "A value: an X25519 public key, which seals.",
        "SecretKey": "A value: a symmetric key, which seals, opens and derives keys.",
        "Fingerprint": "A value: a digest of a public identity, and its formatting.",
        "IdentityError": "A value: the error this kit throws, which the store logs as it throws it."
    ]
}
