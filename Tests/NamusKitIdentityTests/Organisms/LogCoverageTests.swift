import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// Every operation in this kit that reads or writes, changes state, makes a decision or fails writes to the log it's
/// given: at the level docs/KITS.md sets, under its type's category, with names and fingerprints redacted and no keys.
///
/// Each test names keys with names that start with "alice", and checks that no message shows them, the fingerprints
/// or the keys. The tests drive ``KeyRing`` and ``InstallAttestation``, so they sit with the organisms; they're in
/// LogCoverageTests+KeyRing.swift and LogCoverageTests+Attestation.swift. LogCoverageTests+Sealing.swift logs what
/// ``PassphraseSealing`` throws, as its caller does.
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let secrets = TestSecretStore()

    /// The log the ring is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func makeRing(namespace: String = "identities") -> KeyRing<Identity> {
        KeyRing(secrets: secrets, namespace: namespace, log: log)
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
    /// name the test used, the fingerprint, public identity or private keys of any of `identities`, or any of
    /// `signingKeys` or its verifying key. A private key counts as shown in any of its ``storedForms(of:)``.
    func expectNothingPersonal(
        revealing identities: [Identity] = [],
        signingKeys: [SigningKey] = [],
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
            ] + Self.storedForms(of: identity)
        } + signingKeys.flatMap { key in
            [Self.hex(key.rawRepresentation), Self.hex(key.verifyingKey.rawRepresentation)] + Self.storedForms(of: key)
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

    /// The forms a log could show a key's stored bytes in: as a ring keeps them, with the format byte, and without it;
    /// each in every ``encodedForms(of:)``.
    static func storedForms<Key: StoredKey>(of key: Key) -> [String] {
        [Data([Key.storedFormat]) + key.storedBytes, key.storedBytes].flatMap(encodedForms(of:))
    }

    /// The forms a log could show bytes in as text: hex, base64 and base64url, without padding.
    static func encodedForms(of bytes: Data) -> [String] {
        let base64 = bytes.base64EncodedString().trimmingCharacters(in: CharacterSet(charactersIn: "="))
        return [hex(bytes), base64, base64.replacing("+", with: "-").replacing("/", with: "_")]
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "KeyRing": "identity.key-ring",
        "IdentityStore": "identity.key-ring",
        "InstallAttestation": "identity.install-attestation"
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
        "IdentityError": "A value: the error this kit throws, which the ring logs as it throws it.",
        "StoredKey": "A protocol: a key's stored form, pure value code the ring calls and logs around.",
        "AppAttestService": "A protocol: the device's App Attest service, which the attestation calls and logs around.",
        "AppAttestError": "A value: the App Attest service's error, which the attestation logs as it handles it.",
        "SystemAppAttest": "An adapter: it passes each call to the system's App Attest service and maps what failed.",
        "AttestationClientData": "A value: the client data a proof is over, and its hash; pure value code.",
        "PassphraseSealing": "Pure cryptography: it throws what went wrong, which its caller logs by name only.",
        "PassphraseStrength": "A value: scrypt's cost for sealing with a passphrase.",
        "SealedSecret": "A value: a secret sealed with a passphrase, in its parts."
    ]
}
