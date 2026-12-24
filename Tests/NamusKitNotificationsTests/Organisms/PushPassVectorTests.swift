import CryptoKit
import Foundation
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// The relay vectors' `push-passes` area: push passes sealed by the kit's own code in a push relay's format, for a
/// relay's tests to open, and requests that set an install's lines, signed by it, for a relay's tests to read.
///
/// HPKE makes a fresh encapsulated key for every pass, so the pass cases seal to a recipient whose ephemeral key is
/// pinned: their bytes come out the same on every run. CryptoKit's Ed25519 signatures differ on every run, so a set
/// case carries what the signature covers rather than a signature, and its install key's private half, for a relay to
/// sign that with and check that its own reading gives the same bytes. Every key, label, token and audience is the
/// tests', and no relay uses them.
///
/// A relay reads a pass case (`input.kind` "pass") as: open `expect.sealed` with `input.serverPrivateKey` under
/// `input.serverKeyID` and `input.passLabel`, which gives `expect.plaintext`, holding the input's classes, times,
/// audience, install key and tokens; the line that names the pass's audience has the key `expect.entryKey`. It reads a
/// set case (`input.kind` "set") as: the request `expect.request`, as the relay gets it but without its `"sig"`, is
/// signed over `expect.message` under `input.linesLabel` by `input.installPrivateKey`; its entries are those of
/// `input.entries`, in that order. Bytes are lowercase hex; times are whole seconds since 1970.
struct PushPassVectorTests {
    /// The time of every case's request, and of most passes: 1 January 2026, as the test clocks start.
    static let time: Int64 = 1_767_225_600
    /// How long the relay is asked to keep each line that denies: a pass book's default.
    static let lineLife: Int64 = 399 * 86_400

    /// The bytes of `name`'s case for `use`, the same on every run: SHA-256 over the case's name, the use and a
    /// counter, in as many blocks as `count` takes.
    static func bytes(_ name: String, _ use: String, count: Int) -> Data {
        var bytes = Data()
        var block = 0
        while bytes.count < count {
            bytes.append(contentsOf: SHA256.hash(data: Data("push-passes/\(name)/\(use)/\(block)".utf8)))
            block += 1
        }
        return bytes.prefix(count)
    }

    // MARK: The passes

    /// One pass case: the relay's key and label, what the pass allows and when, and the size of each token.
    struct PassSample: Sendable, CustomTestStringConvertible {
        let name: String
        let keyID: UInt8
        let label: Data
        let classes: PushClasses
        let madeAt: Int64
        let softEnd: Int64
        let voipTokenByteCount: Int
        let alertTokenByteCount: Int

        var testDescription: String { name }

        init(
            _ name: String,
            keyID: UInt8 = 1,
            label: Data = PushRelayConfiguration.Labels.example.pass,
            classes: UInt8,
            madeAt: Int64 = PushPassVectorTests.time,
            voip: Int = 32,
            alert: Int = 32
        ) {
            self.name = name
            self.keyID = keyID
            self.label = label
            self.classes = PushClasses(rawValue: classes)
            self.madeAt = madeAt
            softEnd = madeAt + 90 * 86_400
            voipTokenByteCount = voip
            alertTokenByteCount = alert
        }

        /// The case's server key, which no relay holds.
        func serverKey() throws -> PrivateAgreementKey {
            try PrivateAgreementKey(rawRepresentation: PushPassVectorTests.bytes(name, "server-key", count: 32))
        }

        /// The case's install key.
        func installKey() throws -> SigningKey {
            try SigningKey(rawRepresentation: PushPassVectorTests.bytes(name, "install-key", count: 32))
        }

        /// The case's VoIP token.
        var voipToken: Data {
            PushPassVectorTests.bytes(name, "voip-token", count: voipTokenByteCount)
        }

        /// What the case's pass carries.
        func contents() throws -> PushPassLayout.Contents {
            PushPassLayout.Contents(
                classes: classes,
                madeAt: madeAt,
                softEnd: softEnd,
                audience: try #require(PassAudience(bytes: PushPassVectorTests.bytes(name, "audience", count: 8))),
                installKey: try installKey().verifyingKey,
                holder: .person(voipToken: voipToken),
                alertToken: PushPassVectorTests.bytes(name, "alert-token", count: alertTokenByteCount)
            )
        }
    }

    /// The pass cases: a token of each kind and both, the longest tokens, other keys, another label, later times.
    static let passSamples = [
        PassSample("pass-both-tokens", classes: 0b0001_0001),
        PassSample("pass-voip-only", classes: 0b0000_0001, alert: 0),
        PassSample("pass-alert-only", classes: 0b0001_0000, voip: 0),
        PassSample("pass-longest-tokens", classes: 0b1111_1111, voip: 96, alert: 96),
        PassSample("pass-second-key", keyID: 2, classes: 0b0000_0011),
        PassSample("pass-highest-key-id", keyID: 255, classes: 0b0000_0001),
        PassSample("pass-other-label", label: Data("example-push/v2/pass".utf8), classes: 0b0001_0001),
        PassSample("pass-times-past-32-bits", classes: 0b0001_0001, madeAt: 5_000_000_000)
    ]

    /// Seals `sample`'s pass with the kit's own code, to the case's key with the pinned ephemeral key.
    static func sealed(_ sample: PassSample) throws -> Data {
        let recipient = try PinnedEphemeralRecipient(try sample.serverKey().publicKey)
        return try PushPassLayout(label: sample.label).seal(try sample.contents(), keyID: sample.keyID, to: recipient)
    }

    @Test(arguments: passSamples)
    func eachPassOpensAsTheFormatSays(_ sample: PassSample) throws {
        let sealed = try Self.sealed(sample)
        let server = TestPushServer(keys: [sample.keyID: try sample.serverKey()], labels: .example)
        let opened = try server.openPass(sealed, label: sample.label)
        let contents = try sample.contents()

        #expect(sealed.count == 305)
        #expect(sealed[1..<33] == PinnedEphemeralKey().publicKey.key.rawRepresentation)
        #expect(opened.keyID == sample.keyID)
        #expect(opened.classes == sample.classes.rawValue)
        #expect(opened.madeAt == sample.madeAt)
        #expect(opened.softEnd == sample.softEnd)
        #expect(opened.audience == contents.audience.bytes)
        #expect(opened.installKey == contents.installKey.rawRepresentation)
        #expect(opened.voipToken == sample.voipToken)
        #expect(opened.alertToken == contents.alertToken)
        #expect(opened.plaintext == (try PushPassLayout.plaintext(of: contents)))
    }

    @Test func thePinnedEphemeralKeyMakesTheSamePassEachTime() throws {
        let sample = Self.passSamples[0]

        #expect(try Self.sealed(sample) == Self.sealed(sample))
    }

    @Test func theLongestTokensFillAllButThePassesLastFourBytes() throws {
        let longest = try #require(Self.passSamples.first { $0.name == "pass-longest-tokens" })
        let contents = try longest.contents()
        let plaintext = try PushPassLayout.plaintext(of: contents)

        #expect(plaintext.count == 256)
        #expect(plaintext[58] == 96)
        #expect(plaintext[155] == 96)
        #expect(plaintext[156..<252] == contents.alertToken)
        #expect(plaintext[252...].allSatisfy { $0 == 0 })
    }

    // MARK: The lines

    /// One set case: the label, a not-before time or none, and whether each line denies or is taken away.
    struct SetSample: Sendable, CustomTestStringConvertible {
        let name: String
        let label: Data
        let notBefore: Int64?
        /// Whether each line denies, in the order of their audiences' bytes, as a pass book sends them.
        let denies: [Bool]

        var testDescription: String { name }

        init(
            _ name: String,
            label: Data = PushRelayConfiguration.Labels.example.lines,
            notBefore: Int64? = nil,
            denies: [Bool]
        ) {
            self.name = name
            self.label = label
            self.notBefore = notBefore
            self.denies = denies
        }

        /// The case's request ID.
        var requestID: Data {
            PushPassVectorTests.bytes(name, "request-id", count: 16)
        }

        /// The case's install key.
        func installKey() throws -> SigningKey {
            try SigningKey(rawRepresentation: PushPassVectorTests.bytes(name, "install-key", count: 32))
        }

        /// The lines' audiences, in the order of their bytes.
        var audiences: [PassAudience] {
            denies.indices
                .map { PushPassVectorTests.bytes(name, "audience-\($0)", count: 8) }
                .sorted { $0.lexicographicallyPrecedes($1) }
                .compactMap(PassAudience.init(bytes:))
        }

        /// The request's lines.
        var entries: [PushLineRequest.Entry] {
            zip(audiences, denies).map { PushLineRequest.Entry(audience: $0, denies: $1) }
        }
    }

    /// The set cases: lines that deny, lines taken away and both, a not-before time alone and with a line, as many
    /// lines as a request carries, and another label.
    static let setSamples = [
        SetSample("set-deny", denies: [true]),
        SetSample("set-deny-several", denies: [true, true, true]),
        SetSample("set-clear", denies: [false]),
        SetSample("set-deny-and-clear", denies: [true, false, true, false]),
        SetSample("set-not-before", notBefore: time, denies: []),
        SetSample("set-not-before-and-a-line", notBefore: time - 3_600, denies: [true]),
        SetSample("set-most-entries", denies: Array(repeating: true, count: PushPassBook.blockLimit)),
        SetSample("set-other-label", label: Data("example-push/v2/set".utf8), denies: [true, false])
    ]

    /// What the kit makes of one set case: the request as the relay gets it, and what its signature covers.
    struct MadeSet {
        let request: [String: JSONValue]
        let message: Data
    }

    /// Makes `sample`'s request with the kit's own code, with the `"id"`, `"ts"` and `"op"` a push relay client adds.
    static func made(_ sample: SetSample) throws -> MadeSet {
        let key = try sample.installKey()
        let lines = PushLineRequest(label: sample.label)
        var request = try lines.fields(
            sample.entries,
            notBefore: sample.notBefore,
            lineLife: lineLife,
            requestID: sample.requestID,
            timestamp: time,
            signedWith: key
        )
        request["id"] = .string(Base64URL.encode(sample.requestID))
        request["ts"] = .number(Double(time))
        request["op"] = .string(PushPassBook.linesOperation)
        let message = lines.message(
            sample.entries,
            notBefore: sample.notBefore,
            lineLife: lineLife,
            requestID: sample.requestID,
            timestamp: time,
            installKey: key.verifyingKey
        )
        return MadeSet(request: request, message: message)
    }

    @Test(arguments: setSamples)
    func eachSetIsSignedOverWhatTheFormatSays(_ sample: SetSample) throws {
        let made = try Self.made(sample)
        let key = try sample.installKey().verifyingKey
        let request = ScriptedPushRelay.Received(keyID: 1, fields: made.request)
        let entries = PushPassBookFixture.entries(of: request)

        #expect(try PushPassBookFixture.signedBytes(of: request, under: sample.label) == made.message)
        #expect(try PushPassBookFixture.isSignedAsTheFormatSays(request, by: key, under: sample.label))
        #expect(made.request["install"] == .string(key.base64URLEncodedString()))
        try #require(entries.count == sample.denies.count)
        for (entry, (audience, denies)) in zip(entries, zip(sample.audiences, sample.denies)) {
            #expect(entry["k"] == .string(PushPassBookFixture.entryKey(installKey: key, audience: audience)))
            #expect(entry["deny"] == .bool(denies))
            #expect(entry["quiet_until"] == 0)
            #expect(entry["until"] == .number(Double(denies ? Self.time + Self.lineLife : 0)))
        }
    }

    @Test func eachCaseHasKeysOfItsOwn() throws {
        let serverKeys = try Self.passSamples.map { try $0.serverKey().rawRepresentation }
        let installKeys = try Self.passSamples.map { try $0.installKey().rawRepresentation }
            + Self.setSamples.map { try $0.installKey().rawRepresentation }

        #expect(Set(serverKeys).count == serverKeys.count)
        #expect(Set(installKeys).count == installKeys.count)
    }

    // MARK: The area

    @Test func thePushPassesAreaIsWhatTheKitMakes() throws {
        let passes = try Self.passSamples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: try PassInput(sample: sample),
                expect: try PassExpect(sample: sample, sealed: Self.sealed(sample))
            )
        }
        let sets = try Self.setSamples.map { sample in
            let made = try Self.made(sample)
            var request = made.request
            request["sig"] = nil
            return RelayVectors.Case(
                sample.name,
                input: try SetInput(sample: sample),
                expect: SetExpect(message: Hex.encode(made.message), request: request)
            )
        }
        try RelayVectors.check(area: "push-passes", passes + sets)
    }
}

// MARK: The cases as the area writes them

extension PushPassVectorTests {
    /// What a pass case starts from: the relay's key and label, the pinned ephemeral key, and what the pass carries.
    struct PassInput: Encodable, Sendable {
        let alertToken: String
        let audience: String
        let classes: UInt8
        let ephemeralPrivateKey: String
        let installKey: String
        let kind = "pass"
        let madeAt: Int64
        let passLabel: String
        let serverKeyID: UInt8
        let serverPrivateKey: String
        let softEnd: Int64
        let voipToken: String

        init(sample: PassSample) throws {
            let contents = try sample.contents()
            alertToken = Hex.encode(contents.alertToken)
            audience = Hex.encode(contents.audience.bytes)
            classes = contents.classes.rawValue
            ephemeralPrivateKey = Hex.encode(PinnedEphemeralKey.rawRepresentation)
            installKey = Hex.encode(contents.installKey.rawRepresentation)
            madeAt = contents.madeAt
            passLabel = Hex.encode(sample.label)
            serverKeyID = sample.keyID
            serverPrivateKey = Hex.encode(try sample.serverKey().rawRepresentation)
            softEnd = contents.softEnd
            voipToken = Hex.encode(sample.voipToken)
        }
    }

    /// What the format makes of a pass case: the bytes inside, the sealed pass, and its audience's entry key.
    struct PassExpect: Encodable, Sendable {
        let entryKey: String
        let plaintext: String
        let sealed: String

        init(sample: PassSample, sealed: Data) throws {
            let contents = try sample.contents()
            let key = PushLineRequest.entryKey(installKey: contents.installKey, audience: contents.audience)
            entryKey = Hex.encode(key)
            plaintext = Hex.encode(try PushPassLayout.plaintext(of: contents))
            self.sealed = Hex.encode(sealed)
        }
    }

    /// What a set case starts from: the install key, the label, the request's ID and time, how long a line that
    /// denies lasts, the not-before time if any, and each line's audience and whether it denies.
    struct SetInput: Encodable, Sendable {
        let entries: [SetEntryInput]
        let installKey: String
        let installPrivateKey: String
        let kind = "set"
        let lineLife: Int64
        let linesLabel: String
        let notBefore: Int64?
        let requestID: String
        let time: Int64

        init(sample: SetSample) throws {
            let key = try sample.installKey()
            entries = sample.entries.map { SetEntryInput(audience: Hex.encode($0.audience.bytes), deny: $0.denies) }
            installKey = Hex.encode(key.verifyingKey.rawRepresentation)
            installPrivateKey = Hex.encode(key.rawRepresentation)
            lineLife = PushPassVectorTests.lineLife
            linesLabel = Hex.encode(sample.label)
            notBefore = sample.notBefore
            requestID = Hex.encode(sample.requestID)
            time = PushPassVectorTests.time
        }
    }

    /// One line of a set case: its audience, and whether it denies or is taken away.
    struct SetEntryInput: Encodable, Sendable {
        let audience: String
        let deny: Bool
    }

    /// What the format makes of a set case: what the signature covers, and the request without its signature.
    struct SetExpect: Encodable, Sendable {
        let message: String
        let request: [String: JSONValue]
    }
}
