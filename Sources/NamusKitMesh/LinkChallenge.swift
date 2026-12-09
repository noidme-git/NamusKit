import Foundation
import NamusKitIdentity
import NamusKitWire

/// A random nonce a device sends on a link as it opens, so the device at the other end can prove who it is on that
/// link.
///
/// ```
/// kind u8 (3) | nonce (16 bytes)
/// ```
///
/// An announce can't prove that its sender is at the other end of the link it came by: a neighbour can pass on
/// another device's announce as if it were its own. So a link leads straight to an identity only once that identity
/// has signed the nonce sent on that very link (see ``LinkProof``). Challenges and proofs stay on their link: they're
/// never relayed.
///
/// A device that passes challenges and proofs between two others as they happen (a relay attack) can't be told from a
/// device that really links them. It is then one more relay between the two, as it would be if it relayed their
/// packets.
struct LinkChallenge: Sendable, Hashable {
    /// The frame kind that marks a challenge.
    static let kind: UInt8 = 3
    /// How many random bytes a challenge holds.
    static let nonceLength = 16

    var nonce: Data

    init(nonce: Data) {
        self.nonce = nonce
    }

    init?(decoding bytes: Data) {
        var reader = ByteReader(bytes)
        do {
            guard try reader.read(UInt8.self) == Self.kind else { return nil }
            nonce = try reader.readBytes(count: Self.nonceLength)
            try reader.expectEnd()
        } catch {
            return nil
        }
    }

    func encoded() -> Data {
        var writer = ByteWriter(capacity: 1 + nonce.count)
        writer.write(Self.kind)
        writer.write(nonce)
        return writer.data
    }
}

/// A device's answer to a ``LinkChallenge``: its public identity, and its signature over the challenge's nonce.
///
/// ```
/// kind u8 (4) | identity (65 bytes) | signature (64 bytes)
/// ```
struct LinkProof: Sendable, Hashable {
    /// The frame kind that marks a proof.
    static let kind: UInt8 = 4
    private static let signingLabel = Data("mesh-link-v1".utf8)

    var identity: PublicIdentity
    var signature: Signature

    /// Answers `challenge` as `identity`.
    init(answering challenge: LinkChallenge, as identity: Identity) throws(IdentityError) {
        self.identity = identity.publicIdentity
        signature = try identity.signingKey.signature(for: Self.signedBytes(challenge))
    }

    init?(decoding bytes: Data) {
        var reader = ByteReader(bytes)
        do {
            guard try reader.read(UInt8.self) == Self.kind else { return nil }
            identity = try PublicIdentity(rawRepresentation: reader.readBytes(count: Packet.publicIdentityLength))
            signature = try Signature(rawRepresentation: reader.readBytes(count: Packet.signatureLength))
            try reader.expectEnd()
        } catch {
            return nil
        }
    }

    func encoded() -> Data {
        var writer = ByteWriter(capacity: 1 + Packet.publicIdentityLength + Packet.signatureLength)
        writer.write(Self.kind)
        writer.write(identity.rawRepresentation)
        writer.write(signature.rawRepresentation)
        return writer.data
    }

    /// Whether this proof answers `challenge`: its signature over the challenge checks against its identity.
    func answers(_ challenge: LinkChallenge) -> Bool {
        identity.verifyingKey.isValidSignature(signature, for: Self.signedBytes(challenge))
    }

    private static func signedBytes(_ challenge: LinkChallenge) -> Data {
        signingLabel + challenge.nonce
    }
}
