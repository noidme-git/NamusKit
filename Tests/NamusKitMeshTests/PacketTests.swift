import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

@Suite struct PacketTests {
    let identity = Identity()

    func signedPacket(
        recipient: PeerID? = PeerID(rawValue: 0xBEEF),
        content: Data = Data("hello".utf8)
    ) throws -> Packet {
        var packet = Packet(
            kind: .message,
            id: 42,
            timestamp: 1_800_000_000_000,
            sender: PeerID(rawValue: 0xCAFE),
            recipient: recipient,
            hopLimit: 7
        )
        try packet.sign(MessageContent.encoded(content), with: identity.signingKey)
        return packet
    }

    @Test(arguments: [PeerID(rawValue: 0xBEEF), nil])
    func aPacketReadsBackAsItWasWritten(recipient: PeerID?) throws {
        let packet = try signedPacket(recipient: recipient)
        let decoded = try #require(Packet(decoding: packet.encoded()))
        #expect(decoded == packet)
        #expect(decoded.recipient == recipient)
        #expect(MessageContent.payload(decoding: decoded.content) == Data("hello".utf8))
    }

    @Test func theSignatureChecksAgainstItsSendersKeyOnly() throws {
        let packet = try signedPacket()
        #expect(packet.isSigned(by: identity.signingKey.verifyingKey))
        #expect(!packet.isSigned(by: Identity().signingKey.verifyingKey))
    }

    @Test func relaysChangingTheHopFieldsKeepTheSignature() throws {
        var packet = try signedPacket()
        packet.hopLimit = 3
        packet.hopCount = 4
        #expect(packet.isSigned(by: identity.signingKey.verifyingKey))
    }

    @Test func changingWhatTheSignatureCoversBreaksIt() throws {
        let packet = try signedPacket()
        var otherSender = packet
        otherSender.sender = PeerID(rawValue: 0xDEAD)
        var otherRecipient = packet
        otherRecipient.recipient = nil
        var otherTimestamp = packet
        otherTimestamp.timestamp += 1
        var otherID = packet
        otherID.id += 1
        var otherBody = packet
        otherBody.body[0] ^= 1
        for tampered in [otherSender, otherRecipient, otherTimestamp, otherID, otherBody] {
            #expect(!tampered.isSigned(by: identity.signingKey.verifyingKey))
        }
    }

    @Test func aPacketOfOneKindDoesNotCheckAsAnother() throws {
        var packet = try signedPacket(recipient: nil)
        packet.kind = .announce
        #expect(!packet.isSigned(by: identity.signingKey.verifyingKey))
    }

    @Test func bytesThatAreNotAPacketDoNotRead() throws {
        let bytes = try signedPacket().encoded()
        #expect(Packet(decoding: Data()) == nil)
        #expect(Packet(decoding: bytes.prefix(20)) == nil, "truncated header")
        var unknownKind = bytes
        unknownKind[0] = 9
        #expect(Packet(decoding: unknownKind) == nil)
        var unknownFlag = bytes
        unknownFlag[1] |= 0x80
        #expect(Packet(decoding: unknownFlag) == nil)
        let headerOnly = bytes.prefix(36)
        #expect(Packet(decoding: headerOnly) == nil, "no room for a signature")
    }

    @Test func anAnnounceCarriesItsIdentityAndAnnouncement() throws {
        let content = AnnounceContent(identity: identity.publicIdentity, announcement: Data("Sam".utf8))
        let decoded = try #require(AnnounceContent(decoding: content.encoded()))
        #expect(decoded == content)
    }

    @Test func anAnnounceLongerThanTheMaximumDoesNotRead() throws {
        let content = AnnounceContent(
            identity: identity.publicIdentity,
            announcement: .pattern(count: Mesh.maximumAnnouncementLength + 1)
        )
        #expect(AnnounceContent(decoding: content.encoded()) == nil)
        var extra = AnnounceContent(identity: identity.publicIdentity, announcement: Data()).encoded()
        extra.append(0)
        #expect(AnnounceContent(decoding: extra) == nil, "trailing bytes")
    }

    @Test func aMessageWithTrailingBytesDoesNotRead() {
        var bytes = MessageContent.encoded(Data("hi".utf8))
        #expect(MessageContent.payload(decoding: bytes) == Data("hi".utf8))
        bytes.append(1)
        #expect(MessageContent.payload(decoding: bytes) == nil)
    }
}
