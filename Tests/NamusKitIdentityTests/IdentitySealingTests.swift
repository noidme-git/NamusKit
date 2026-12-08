import Foundation
@testable import NamusKitIdentity
import Testing

struct IdentitySealingTests {
    // MARK: Known answers

    @Test("A signed message made by an independent implementation opens to its message and sender",
          .tags(.knownAnswer))
    func knownSignedMessageOpens() throws {
        let recipient = try secondKnownIdentity(agreementKey: Vectors.hpkeRecipientPrivateKey)
        let opened = try recipient.open(
            Data(hex: Vectors.signedMessage),
            authenticating: Data(hex: Vectors.hpkeAssociatedData)
        )
        #expect(opened.message == (try Data(hex: Vectors.hpkePlaintext)))
        #expect(opened.sender == (try knownIdentity().publicIdentity))
    }

    @Test("The same signed content sealed on to another identity doesn't open there", .tags(.knownAnswer))
    func knownForwardedMessageFails() throws {
        let otherRecipient = try secondKnownIdentity()
        #expect(throws: IdentityError.authenticationFailed) {
            try otherRecipient.open(
                Data(hex: Vectors.forwardedSignedMessage),
                authenticating: Data(hex: Vectors.hpkeAssociatedData)
            )
        }
    }

    // MARK: Sealing and opening

    @Test("A signed message opens to the message and its sender, and is 178 bytes longer",
          arguments: [0, 1, 64, 65_536])
    func sealThenOpen(length: Int) throws {
        let sender = Identity()
        let recipient = Identity()
        let message = Data((0 ..< length).map { UInt8(truncatingIfNeeded: $0) })
        let header = Data("header".utf8)
        let sealed = try sender.seal(message, to: recipient.publicIdentity, authenticating: header)
        #expect(sealed.count == length + 178)
        let opened = try recipient.open(sealed, authenticating: header)
        #expect(opened.message == message)
        #expect(opened.sender == sender.publicIdentity)
    }

    @Test("Associated data can be left out on both sides")
    func associatedDataIsOptional() throws {
        let sender = Identity()
        let recipient = Identity()
        let message = Data("hello".utf8)
        let opened = try recipient.open(sender.seal(message, to: recipient.publicIdentity))
        #expect(opened.message == message)
        #expect(opened.sender == sender.publicIdentity)
    }

    @Test("Sealing the same message twice gives different data")
    func sealsDiffer() throws {
        let sender = Identity()
        let recipient = Identity().publicIdentity
        let message = Data("same message".utf8)
        #expect(try sender.seal(message, to: recipient) != sender.seal(message, to: recipient))
    }

    @Test("An identity can seal a message to itself")
    func sealingToItself() throws {
        let identity = Identity()
        let message = Data("note".utf8)
        let opened = try identity.open(identity.seal(message, to: identity.publicIdentity))
        #expect(opened.message == message)
        #expect(opened.sender == identity.publicIdentity)
    }

    @Test("A signed message inside a larger buffer opens")
    func sealedMessageInsideABufferOpens() throws {
        let sender = Identity()
        let recipient = Identity()
        let message = Data("hello".utf8)
        let buffer = try Data([0xAA, 0xBB]) + sender.seal(message, to: recipient.publicIdentity) + Data([0xCC])
        #expect(try recipient.open(buffer.dropFirst(2).dropLast()).message == message)
    }

    // MARK: Who can open it, and what it proves

    @Test("A recipient that seals the signed content on to someone else can't make it open there")
    func forwardedContentFails() throws {
        let alice = Identity()
        let bob = Identity()
        let carol = Identity()
        let header = Data("header".utf8)
        let sealed = try alice.seal(Data("meet at noon".utf8), to: bob.publicIdentity, authenticating: header)
        let content = try SealedMessageFormat.signed.open(sealed, with: bob.agreementKey.key, authenticating: header)
        let forwarded = try SealedMessageFormat.signed.seal(
            content,
            to: carol.publicIdentity.agreementKey.key,
            authenticating: header
        )
        #expect(throws: IdentityError.authenticationFailed) {
            try carol.open(forwarded, authenticating: header)
        }
    }

    @Test("A sender identity that didn't make the signature is refused")
    func borrowedSignatureFails() throws {
        let alice = Identity()
        let eve = Identity()
        let bob = Identity()
        let sealed = try alice.seal(Data("hello".utf8), to: bob.publicIdentity)
        let content = try SealedMessageFormat.signed.open(sealed, with: bob.agreementKey.key, authenticating: Data())
        let claimingEve = eve.publicIdentity.rawRepresentation + content.dropFirst(PublicIdentity.byteCount)
        let resealed = try SealedMessageFormat.signed.seal(
            claimingEve,
            to: bob.publicIdentity.agreementKey.key,
            authenticating: Data()
        )
        #expect(throws: IdentityError.authenticationFailed) {
            try bob.open(resealed)
        }
    }

    @Test("Another identity can't open it")
    func otherRecipientFails() throws {
        let sealed = try Identity().seal(Data("hello".utf8), to: Identity().publicIdentity)
        #expect(throws: IdentityError.authenticationFailed) {
            try Identity().open(sealed)
        }
    }

    @Test("Other associated data can't open it")
    func otherAssociatedDataFails() throws {
        let sender = Identity()
        let recipient = Identity()
        let sealed = try sender.seal(
            Data("hello".utf8),
            to: recipient.publicIdentity,
            authenticating: Data("message-1".utf8)
        )
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed, authenticating: Data("message-2".utf8))
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(sealed)
        }
    }

    @Test("An anonymous sealed message doesn't open as a signed one, nor a signed one as anonymous")
    func formatsDontMix() throws {
        let sender = Identity()
        let recipient = Identity()
        let message = Data(repeating: 0x42, count: 200)
        let anonymous = try recipient.publicIdentity.agreementKey.seal(message)
        let signed = try sender.seal(message, to: recipient.publicIdentity)
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.open(anonymous)
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try recipient.agreementKey.open(signed)
        }
    }

    // MARK: Damaged data

    @Test("Any changed byte after the version makes opening fail")
    func changedBytesFail() throws {
        let sender = Identity()
        let recipient = Identity()
        let sealed = try sender.seal(Data("attack at dawn".utf8), to: recipient.publicIdentity)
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
        let recipient = Identity()
        var sealed = try Identity().seal(Data("hello".utf8), to: recipient.publicIdentity)
        sealed[0] = version
        #expect(throws: IdentityError.unsupportedVersion) {
            try recipient.open(sealed)
        }
    }

    @Test("Data too short for a key and a tag is malformed", arguments: [0, 1, 48])
    func shortDataIsMalformed(length: Int) {
        let sealed = Data([1] + [UInt8](repeating: 0, count: 48)).prefix(length)
        #expect(throws: IdentityError.malformedSealedData) {
            try Identity().open(sealed)
        }
    }

    @Test("Sealed content too short for a sender and a signature is malformed")
    func shortContentIsMalformed() throws {
        let recipient = Identity()
        let content = Identity().publicIdentity.rawRepresentation + Data(count: Signature.byteCount - 1)
        let sealed = try SealedMessageFormat.signed.seal(
            content,
            to: recipient.publicIdentity.agreementKey.key,
            authenticating: Data()
        )
        #expect(throws: IdentityError.malformedSealedData) {
            try recipient.open(sealed)
        }
    }

    @Test("Sealed content whose sender doesn't parse is malformed")
    func unreadableSenderIsMalformed() throws {
        let recipient = Identity()
        var sender = Identity().publicIdentity.rawRepresentation
        sender[sender.startIndex] = 2
        let sealed = try SealedMessageFormat.signed.seal(
            sender + Data(count: Signature.byteCount) + Data("hello".utf8),
            to: recipient.publicIdentity.agreementKey.key,
            authenticating: Data()
        )
        #expect(throws: IdentityError.malformedSealedData) {
            try recipient.open(sealed)
        }
    }
}
