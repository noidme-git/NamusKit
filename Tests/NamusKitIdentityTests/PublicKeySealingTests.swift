import Foundation
@testable import NamusKitIdentity
import Testing

struct PublicKeySealingTests {
    // MARK: Known answers

    @Test("RFC 9180's first base-mode encryption opens with its info", .tags(.knownAnswer))
    func knownEncryptionOpens() throws {
        let recipient = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.hpkeRecipientPrivateKey))
        let recipientPublicKey = try Data(hex: Vectors.hpkeRecipientPublicKey)
        try #require(recipient.publicKey.rawRepresentation == recipientPublicKey)
        let sealed = try Data([SealedMessageFormat.version]) + Data(hex: Vectors.hpkeEncapsulatedKey)
            + Data(hex: Vectors.hpkeCiphertext)
        let opened = try SealedMessageFormat(info: Data(hex: Vectors.hpkeInfo)).open(
            sealed,
            with: recipient.key,
            authenticating: Data(hex: Vectors.hpkeAssociatedData)
        )
        let plaintext = try Data(hex: Vectors.hpkePlaintext)
        #expect(opened == plaintext)
    }

    @Test("A message sealed in this kit's format by an independent implementation opens", .tags(.knownAnswer))
    func knownSealedMessageOpens() throws {
        let recipient = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.hpkeRecipientPrivateKey))
        let opened = try recipient.open(
            Data(hex: Vectors.sealedMessage),
            authenticating: Data(hex: Vectors.hpkeAssociatedData)
        )
        #expect(opened == (try Data(hex: Vectors.hpkePlaintext)))
    }

    @Test("A message sealed under another HPKE info doesn't open")
    func otherInfoFails() throws {
        let recipient = PrivateAgreementKey()
        let sealed = try SealedMessageFormat(info: Data("another-format-v1".utf8)).seal(
            Data("hello".utf8),
            to: recipient.publicKey.key,
            authenticating: Data()
        )
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed)
        }
    }

    // MARK: Sealing and opening

    @Test("A sealed message opens to the message and is 49 bytes longer", arguments: [0, 1, 64, 65_536])
    func sealThenOpen(length: Int) throws {
        let recipient = PrivateAgreementKey()
        let message = Data((0 ..< length).map { UInt8(truncatingIfNeeded: $0) })
        let header = Data("header".utf8)
        let sealed = try recipient.publicKey.seal(message, authenticating: header)
        #expect(sealed.count == length + 49)
        #expect(try recipient.open(sealed, authenticating: header) == message)
    }

    @Test("Associated data can be left out on both sides")
    func associatedDataIsOptional() throws {
        let recipient = PrivateAgreementKey()
        let message = Data("hello".utf8)
        #expect(try recipient.open(recipient.publicKey.seal(message)) == message)
    }

    @Test("Sealing the same message twice gives different data")
    func sealsDiffer() throws {
        let recipient = PrivateAgreementKey().publicKey
        let message = Data("same message".utf8)
        let first = try recipient.seal(message)
        let second = try recipient.seal(message)
        #expect(first != second)
    }

    @Test("A sealed message inside a larger buffer opens")
    func sealedMessageInsideABufferOpens() throws {
        let recipient = PrivateAgreementKey()
        let message = Data("hello".utf8)
        let buffer = try Data([0xAA, 0xBB]) + recipient.publicKey.seal(message) + Data([0xCC])
        #expect(try recipient.open(buffer.dropFirst(2).dropLast()) == message)
    }

    // MARK: Failures

    @Test("Another recipient can't open it")
    func otherRecipientFails() throws {
        let sealed = try PrivateAgreementKey().publicKey.seal(Data("hello".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try PrivateAgreementKey().open(sealed)
        }
    }

    @Test("Other associated data can't open it")
    func otherAssociatedDataFails() throws {
        let recipient = PrivateAgreementKey()
        let sealed = try recipient.publicKey.seal(Data("hello".utf8), authenticating: Data("message-1".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed, authenticating: Data("message-2".utf8))
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed)
        }
    }

    @Test("Any changed byte after the version makes opening fail")
    func changedBytesFail() throws {
        let recipient = PrivateAgreementKey()
        let sealed = try recipient.publicKey.seal(Data("attack at dawn".utf8))
        for index in 1 ..< sealed.count {
            var changed = sealed
            changed[index] ^= 0x01
            #expect(throws: IdentityError.authenticationFailed, "Byte \(index) changed") {
                try recipient.open(changed)
            }
        }
    }

    @Test("An unknown format version is reported as unsupported", arguments: [UInt8(0), 2, 0xFF])
    func unknownVersionIsUnsupported(version: UInt8) throws {
        let recipient = PrivateAgreementKey()
        var sealed = try recipient.publicKey.seal(Data("hello".utf8))
        sealed[0] = version
        #expect(throws: IdentityError.unsupportedVersion) {
            try recipient.open(sealed)
        }
    }

    @Test("Data too short for a key and a tag is malformed", arguments: [0, 1, 48])
    func shortDataIsMalformed(length: Int) {
        let sealed = Data([1] + [UInt8](repeating: 0, count: 48)).prefix(length)
        #expect(throws: IdentityError.malformedSealedData) {
            try PrivateAgreementKey().open(sealed)
        }
    }

    @Test("Cutting off the last byte makes opening fail")
    func truncatedMessageFails() throws {
        let recipient = PrivateAgreementKey()
        let sealed = try recipient.publicKey.seal(Data("attack at dawn".utf8))
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed.dropLast())
        }
    }

    @Test("A secret key can't open a sealed message, nor a private key a secret key's box")
    func formatsDontMix() throws {
        let recipient = PrivateAgreementKey()
        let secretKey = SecretKey()
        let message = Data(repeating: 0x42, count: 64)
        let sealedMessage = try recipient.publicKey.seal(message)
        let box = try secretKey.seal(message)
        #expect(throws: IdentityError.authenticationFailed) {
            try secretKey.open(sealedMessage)
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(box)
        }
    }
}
