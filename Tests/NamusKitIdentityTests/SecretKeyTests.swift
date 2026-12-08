import Foundation
import NamusKitIdentity
import Testing

struct SecretKeyTests {
    // MARK: Known answers

    @Test("RFC 8439's sealed text opens behind the format-version byte", .tags(.knownAnswer))
    func knownSealedTextOpens() throws {
        let key = try SecretKey(rawRepresentation: Data(hex: Vectors.chaChaKey))
        let sealed = try Data([1]) + Data(hex: Vectors.chaChaNonce) + Data(hex: Vectors.chaChaCiphertext)
            + Data(hex: Vectors.chaChaTag)
        let opened = try key.open(sealed, authenticating: Data(hex: Vectors.chaChaAssociatedData))
        #expect(opened == Data(Vectors.chaChaPlaintext.utf8))
    }

    @Test("A derived key matches HKDF with RFC 5869's salt and info", .tags(.knownAnswer))
    func derivedKeyWithSaltAndInfoMatchesKnownAnswer() throws {
        let key = try SecretKey(rawRepresentation: Data(UInt8(0x00) ..< 0x20))
        let derived = key.derivedKey(info: Data(UInt8(0xF0) ... 0xF9), salt: Data(UInt8(0x00) ... 0x0C))
        let expected = try Data(hex: Vectors.derivedKeyWithSaltAndInfo)
        #expect(derived.rawRepresentation == expected)
    }

    @Test("A derived key without a salt matches HKDF's default", .tags(.knownAnswer))
    func derivedKeyWithoutSaltMatchesKnownAnswer() throws {
        let key = try SecretKey(rawRepresentation: Data(UInt8(0x00) ..< 0x20))
        let derived = key.derivedKey(info: Data("messages".utf8))
        let expected = try Data(hex: Vectors.derivedKeyForMessages)
        #expect(derived.rawRepresentation == expected)
    }

    // MARK: Deriving

    @Test("Deriving is repeatable, and other info or salt gives another key")
    func derivationSeparatesPurposes() {
        let key = SecretKey()
        let messages = key.derivedKey(info: Data("messages".utf8)).rawRepresentation
        #expect(key.derivedKey(info: Data("messages".utf8)).rawRepresentation == messages)
        #expect(key.derivedKey(info: Data("receipts".utf8)).rawRepresentation != messages)
        #expect(key.derivedKey(info: Data("messages".utf8), salt: Data([1])).rawRepresentation != messages)
        #expect(key.rawRepresentation != messages)
    }

    // MARK: Sealing and opening

    @Test("Sealed data opens to the message and is 29 bytes longer", arguments: [0, 1, 64, 65_536])
    func sealThenOpen(length: Int) throws {
        let key = SecretKey()
        let message = Data((0 ..< length).map { UInt8(truncatingIfNeeded: $0) })
        let header = Data("header".utf8)
        let sealed = try key.seal(message, authenticating: header)
        #expect(sealed.count == length + 29)
        #expect(try key.open(sealed, authenticating: header) == message)
    }

    @Test("Associated data can be left out on both sides")
    func associatedDataIsOptional() throws {
        let key = SecretKey()
        let message = Data("hello".utf8)
        #expect(try key.open(key.seal(message)) == message)
    }

    @Test("Sealing the same message twice gives different data")
    func sealsDiffer() throws {
        let key = SecretKey()
        let message = Data("same message".utf8)
        let first = try key.seal(message)
        let second = try key.seal(message)
        #expect(first != second)
    }

    @Test("A key rebuilt from its raw bytes opens what the original sealed")
    func rebuiltKeyOpens() throws {
        let key = SecretKey()
        let rebuilt = try SecretKey(rawRepresentation: key.rawRepresentation)
        let message = Data("hello".utf8)
        #expect(try rebuilt.open(key.seal(message)) == message)
    }

    @Test("Sealed data inside a larger buffer opens")
    func sealedDataInsideABufferOpens() throws {
        let key = SecretKey()
        let message = Data("hello".utf8)
        let buffer = try Data([0xAA, 0xBB]) + key.seal(message) + Data([0xCC])
        #expect(try key.open(buffer.dropFirst(2).dropLast()) == message)
    }

    // MARK: Failures

    @Test("Another key can't open it")
    func otherKeyFails() throws {
        let sealed = try SecretKey().seal(Data("hello".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try SecretKey().open(sealed)
        }
    }

    @Test("Other associated data can't open it")
    func otherAssociatedDataFails() throws {
        let key = SecretKey()
        let sealed = try key.seal(Data("hello".utf8), authenticating: Data("message-1".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try key.open(sealed, authenticating: Data("message-2".utf8))
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try key.open(sealed)
        }
    }

    @Test("Any changed byte after the version makes opening fail")
    func changedBytesFail() throws {
        let key = SecretKey()
        let sealed = try key.seal(Data("attack at dawn".utf8))
        for index in 1 ..< sealed.count {
            var changed = sealed
            changed[index] ^= 0x01
            #expect(throws: IdentityError.authenticationFailed, "Byte \(index) changed") {
                try key.open(changed)
            }
        }
    }

    @Test("An unknown format version is reported as unsupported", arguments: [UInt8(0), 2, 0xFF])
    func unknownVersionIsUnsupported(version: UInt8) throws {
        let key = SecretKey()
        var sealed = try key.seal(Data("hello".utf8))
        sealed[0] = version
        #expect(throws: IdentityError.unsupportedVersion) {
            try key.open(sealed)
        }
    }

    @Test("Data too short for a nonce and a tag is malformed", arguments: [0, 1, 28])
    func shortDataIsMalformed(length: Int) {
        let sealed = Data([1] + [UInt8](repeating: 0, count: 28)).prefix(length)
        #expect(throws: IdentityError.malformedSealedData) {
            try SecretKey().open(sealed)
        }
    }

    @Test("Cutting off the last byte makes opening fail")
    func truncatedDataFails() throws {
        let key = SecretKey()
        let sealed = try key.seal(Data("attack at dawn".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try key.open(sealed.dropLast())
        }
    }

    // MARK: Raw form

    @Test("Raw bytes of the wrong length are refused", arguments: [0, 16, 31, 33, 64])
    func wrongLengthIsRefused(length: Int) {
        #expect(throws: IdentityError.invalidKey) {
            try SecretKey(rawRepresentation: Data(repeating: 3, count: length))
        }
    }

    @Test("Its descriptions and mirror never show the key")
    func descriptionsHideTheKey() throws {
        let raw = try Data(hex: Vectors.chaChaKey)
        let key = try SecretKey(rawRepresentation: raw)
        expectRedacted(key, hiding: raw)
        #expect(key.description == "SecretKey(redacted)")
    }
}
