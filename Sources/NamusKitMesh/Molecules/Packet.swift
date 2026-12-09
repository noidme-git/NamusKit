import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitWire

/// A device's short-lived address in packet headers: 8 bytes, changed every ``Mesh/Policy/peerIDLifetime``.
///
/// An ID is derived from the device's verifying key and a random nonce it picks for each ID, and the nonce travels in
/// the signed announce. Anyone can check that an ID belongs to the key that announces it, so no other device can claim
/// it, while the nonce keeps IDs before and after a change from being linked by their bytes.
struct PeerID: Hashable, Sendable, CustomStringConvertible {
    let rawValue: UInt64

    /// How many bytes of nonce an ID is derived from.
    static let nonceLength = 16
    private static let derivationLabel = Data("mesh-peer-id-v1".utf8)

    init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    /// The ID `key` holds with `nonce`: the first 8 bytes of SHA-256 over a label, the key and the nonce.
    init(verifyingKey key: VerifyingKey, nonce: Data) {
        var hash = SHA256()
        hash.update(data: Self.derivationLabel)
        hash.update(data: key.rawRepresentation)
        hash.update(data: nonce)
        rawValue = hash.finalize().prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    var description: String {
        String(rawValue, radix: 16)
    }
}

/// One packet as it travels the mesh, relay to relay: a header that relays read and update, and a body signed by its
/// sender.
///
/// The layout, all integers big-endian:
///
/// ```
/// kind u8 | flags u8 | hopLimit u8 | hopCount u8 | id u64 | timestamp u64 | sender u64 | [recipient u64] | body
/// ```
///
/// `flags` bit 0 says a recipient follows. The body runs to the end, its last 64 bytes the sender's signature over
/// everything but the hop fields, which relays change. A packet is carried whole in one datagram, or split into
/// fragments on a link whose datagrams are too short (see ``Datagram``).
struct Packet: Sendable, Hashable {
    enum Kind: UInt8, Sendable {
        /// The body is a public identity, the app's announcement and a signature.
        case announce = 1
        /// The body is an app payload and a signature.
        case message = 2
    }

    var kind: Kind
    /// How many more transmissions the packet may make, this one included.
    var hopLimit: UInt8
    /// How many relays have sent it on.
    var hopCount: UInt8
    /// Random, the same in every copy, so copies are recognised.
    var id: UInt64
    /// When the sender made it, in milliseconds since 1970.
    var timestamp: UInt64
    var sender: PeerID
    /// Nil for a broadcast.
    var recipient: PeerID?
    /// What the packet carries, then the signature.
    var body: Data

    static let signatureLength = 64
    static let publicIdentityLength = 65
    private static let hasRecipientFlag: UInt8 = 1
    private static let signingLabel = Data("mesh-packet-v1".utf8)

    /// The longest header with a recipient, plus the signature, a payload's length prefix, and a datagram's header.
    static let maximumOverhead = 36 + signatureLength + 4 + Datagram.headerLength

    /// What tells one packet from another: its sender and its ID. Copies share it; a packet from another sender that
    /// reuses the ID doesn't.
    struct Key: Hashable, Sendable {
        var sender: PeerID
        var id: UInt64
    }

    /// The packet's key.
    var key: Key {
        Key(sender: sender, id: id)
    }

    /// The body without its signature.
    var content: Data {
        body.prefix(max(0, body.count - Self.signatureLength))
    }

    /// The signature at the end of the body, or nil when the body is too short to hold one.
    var signature: Signature? {
        guard body.count >= Self.signatureLength else { return nil }
        return try? Signature(rawRepresentation: body.suffix(Self.signatureLength))
    }

    /// Makes `content` the body, followed by `key`'s signature over the packet.
    mutating func sign(_ content: Data, with key: SigningKey) throws(IdentityError) {
        let signature = try key.signature(for: signedBytes(content: content))
        body = content + signature.rawRepresentation
    }

    /// Whether the body's signature is `key`'s.
    func isSigned(by key: VerifyingKey) -> Bool {
        guard let signature else { return false }
        return key.isValidSignature(signature, for: signedBytes(content: content))
    }

    /// What the signature covers: a label, every header field a relay doesn't change, and the content.
    private func signedBytes(content: Data) -> Data {
        var writer = ByteWriter(capacity: Self.signingLabel.count + 34 + content.count)
        writer.write(Self.signingLabel)
        writer.write(kind.rawValue)
        writer.write(flags)
        writer.write(id)
        writer.write(timestamp)
        writer.write(sender.rawValue)
        if let recipient {
            writer.write(recipient.rawValue)
        }
        writer.write(content)
        return writer.data
    }

    private var flags: UInt8 {
        recipient == nil ? 0 : Self.hasRecipientFlag
    }

    /// The packet's bytes.
    func encoded() -> Data {
        var writer = ByteWriter(capacity: 36 + body.count)
        writer.write(kind.rawValue)
        writer.write(flags)
        writer.write(hopLimit)
        writer.write(hopCount)
        writer.write(id)
        writer.write(timestamp)
        writer.write(sender.rawValue)
        if let recipient {
            writer.write(recipient.rawValue)
        }
        writer.write(body)
        return writer.data
    }

}

extension Packet {
    /// Creates an unsigned packet with an empty body: ``sign(_:with:)`` gives it one.
    init(kind: Kind, id: UInt64, timestamp: UInt64, sender: PeerID, recipient: PeerID?, hopLimit: UInt8) {
        self.init(
            kind: kind,
            hopLimit: hopLimit,
            hopCount: 0,
            id: id,
            timestamp: timestamp,
            sender: sender,
            recipient: recipient,
            body: Data()
        )
    }

    /// Reads a packet from its bytes; nil when they don't hold one.
    init?(decoding bytes: Data) {
        var reader = ByteReader(bytes)
        do {
            guard let kind = try Kind(rawValue: reader.read(UInt8.self)) else { return nil }
            let flags = try reader.read(UInt8.self)
            guard flags & ~Self.hasRecipientFlag == 0 else { return nil }
            self.kind = kind
            hopLimit = try reader.read(UInt8.self)
            hopCount = try reader.read(UInt8.self)
            id = try reader.read(UInt64.self)
            timestamp = try reader.read(UInt64.self)
            sender = try PeerID(rawValue: reader.read(UInt64.self))
            recipient = flags & Self.hasRecipientFlag == 0 ? nil : try PeerID(rawValue: reader.read(UInt64.self))
        } catch {
            return nil
        }
        body = reader.readRemainingBytes()
        guard body.count >= Self.signatureLength else { return nil }
    }
}

/// What an announce carries: who sends it, the nonce its peer ID is derived from, and what its app announces.
///
/// ```
/// identity (65 bytes) | nonce (16 bytes) | announcement length u16 | announcement
/// ```
struct AnnounceContent: Sendable, Hashable {
    var identity: PublicIdentity
    var nonce: Data
    var announcement: Data

    /// The longest announce content.
    static let maximumLength = Packet.publicIdentityLength + PeerID.nonceLength + 2 + Mesh.maximumAnnouncementLength

    /// The peer ID the announce's sender holds: the one its packets must carry.
    var peerID: PeerID {
        PeerID(verifyingKey: identity.verifyingKey, nonce: nonce)
    }

    func encoded() -> Data {
        var writer = ByteWriter(capacity: Packet.publicIdentityLength + nonce.count + 2 + announcement.count)
        writer.write(identity.rawRepresentation)
        writer.write(nonce)
        // The mesh keeps announcements to `Mesh.maximumAnnouncementLength`, well inside a two-byte length.
        try? writer.write(announcement, lengthPrefix: .uint16)
        return writer.data
    }

    init(identity: PublicIdentity, nonce: Data, announcement: Data) {
        self.identity = identity
        self.nonce = nonce
        self.announcement = announcement
    }

    init?(decoding bytes: Data) {
        var reader = ByteReader(bytes)
        do {
            let identityBytes = try reader.readBytes(count: Packet.publicIdentityLength)
            identity = try PublicIdentity(rawRepresentation: identityBytes)
            nonce = try reader.readBytes(count: PeerID.nonceLength)
            announcement = try reader.readBytes(lengthPrefix: .uint16)
            try reader.expectEnd()
        } catch {
            return nil
        }
        guard announcement.count <= Mesh.maximumAnnouncementLength else { return nil }
    }
}

/// What a message carries: the app's payload, with its length.
///
/// ```
/// payload length (LEB128) | payload
/// ```
enum MessageContent {
    static func encoded(_ payload: Data) -> Data {
        var writer = ByteWriter(capacity: payload.count + 4)
        try? writer.write(payload, lengthPrefix: .leb128)
        return writer.data
    }

    static func payload(decoding bytes: Data) -> Data? {
        var reader = ByteReader(bytes)
        guard let payload = try? reader.readBytes(lengthPrefix: .leb128), reader.isAtEnd else { return nil }
        return payload
    }
}

/// One datagram on a link: a whole frame, or one fragment of a frame too long for the link.
///
/// ```
/// version u8 (1) | type u8 (1 whole, 2 fragment) | frame
/// version u8 (1) | type u8 (2) | set u64 | index u16 | count u16 | piece
/// ```
///
/// A frame's first byte says what it is: a packet's kind (1 announce, 2 message), or a frame that stays on its link
/// (3 challenge, 4 proof; see ``LinkChallenge``). Fragments belong to a link: a device reassembles the frame, then
/// relays a packet whole, split again for each link it goes on. So links of different lengths mix, and a lost fragment
/// is sent again only over the link it was lost on.
enum Datagram: Sendable, Hashable {
    case packet(Data)
    case fragment(Fragment)

    struct Fragment: Sendable, Hashable {
        /// Random, the same in every fragment of one packet on one link.
        var setID: UInt64
        var index: Int
        var count: Int
        var piece: Data
    }

    static let version: UInt8 = 1
    static let headerLength = 2
    static let fragmentHeaderLength = headerLength + 12
    private static let packetType: UInt8 = 1
    private static let fragmentType: UInt8 = 2

    func encoded() -> Data {
        var writer = ByteWriter()
        writer.write(Self.version)
        switch self {
        case .packet(let bytes):
            writer.write(Self.packetType)
            writer.write(bytes)
        case .fragment(let fragment):
            writer.write(Self.fragmentType)
            writer.write(fragment.setID)
            writer.write(UInt16(fragment.index))
            writer.write(UInt16(fragment.count))
            writer.write(fragment.piece)
        }
        return writer.data
    }

    init?(decoding bytes: Data) {
        var reader = ByteReader(bytes)
        do {
            guard try reader.read(UInt8.self) == Self.version else { return nil }
            switch try reader.read(UInt8.self) {
            case Self.packetType:
                self = .packet(reader.readRemainingBytes())
            case Self.fragmentType:
                let setID = try reader.read(UInt64.self)
                let index = Int(try reader.read(UInt16.self))
                let count = Int(try reader.read(UInt16.self))
                let piece = reader.readRemainingBytes()
                guard count >= 2, index < count, !piece.isEmpty else { return nil }
                self = .fragment(Fragment(setID: setID, index: index, count: count, piece: piece))
            default:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// The datagrams that carry a frame over a link whose datagrams are at most `maximumLength` bytes: the frame whole
    /// when it fits, otherwise its fragments. Nil when the link is too short for even one byte of a fragment, or the
    /// frame would need more fragments than a count can say.
    static func split(_ packet: Data, maximumLength: Int, setID: UInt64) -> [Data]? {
        if packet.count + headerLength <= maximumLength {
            return [Datagram.packet(packet).encoded()]
        }
        let pieceLength = maximumLength - fragmentHeaderLength
        guard pieceLength > 0 else { return nil }
        let count = (packet.count + pieceLength - 1) / pieceLength
        guard count <= Int(UInt16.max) else { return nil }
        return (0 ..< count).map { index in
            let start = packet.startIndex + index * pieceLength
            let piece = packet[start ..< min(start + pieceLength, packet.endIndex)]
            return Datagram.fragment(Fragment(setID: setID, index: index, count: count, piece: Data(piece))).encoded()
        }
    }
}
