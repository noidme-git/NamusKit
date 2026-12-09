import Foundation
import NamusKitWire
import P256K

/// A Nostr public key: the 32-byte x coordinate of a secp256k1 point, as BIP-340 Schnorr signatures use it.
///
/// It names an event's author and verifies their signatures. Make one from a ``PrivateKey``'s
/// ``PrivateKey/publicKey``, or read one from its hex or `npub` form; reading checks that it's a point on the curve.
///
/// ```swift
/// let author = try PublicKey(npub: "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg")
/// let filter = Filter(authors: [author], kinds: [.textNote])
/// ```
///
/// Its `Codable` form is the lowercase hex string the protocol uses.
public struct PublicKey: Sendable, Hashable {
    static let byteCount = 32

    /// The key's 32 bytes: the x coordinate of its point.
    public let rawRepresentation: Data

    /// Reads a public key from its 32 bytes.
    ///
    /// - Throws: ``NostrError/invalidKey`` if there aren't 32 bytes, or no point on the curve has this x coordinate.
    public init(rawRepresentation: some DataProtocol) throws(NostrError) {
        let bytes = Data(rawRepresentation)
        guard bytes.count == Self.byteCount, (try? P256K.Schnorr.XonlyKey(dataRepresentation: bytes)) != nil else {
            throw .invalidKey
        }
        self.rawRepresentation = bytes
    }

    /// Reads a public key from its 64 lowercase hex digits, the form events and filters carry.
    ///
    /// - Throws: ``NostrError/invalidKey`` if the text isn't 64 lowercase hex digits of a point on the curve.
    public init(hexEncoded text: some StringProtocol) throws(NostrError) {
        guard let bytes = LowercaseHex.decode(text, byteCount: Self.byteCount) else { throw .invalidKey }
        try self.init(rawRepresentation: bytes)
    }

    /// Wraps bytes already known to be a valid key, such as those P256K derived.
    init(validatedBytes: Data) {
        rawRepresentation = validatedBytes
    }

    /// The key as 64 lowercase hex digits, the form events and filters carry.
    public func hexEncodedString() -> String {
        Hex.encode(rawRepresentation)
    }

    /// Whether `signature` is a valid BIP-340 Schnorr signature of `message` by this key.
    ///
    /// An event's message is its 32-byte ID; ``Event`` checks that for you whenever one is made or read.
    public func isValidSignature(_ signature: SchnorrSignature, for message: some DataProtocol) -> Bool {
        guard let key = try? P256K.Schnorr.XonlyKey(dataRepresentation: rawRepresentation),
              let schnorr = try? P256K.Schnorr.SchnorrSignature(dataRepresentation: signature.rawRepresentation) else {
            return false
        }
        return key.isValid(schnorr, for: Array(message))
    }
}

extension PublicKey: CustomStringConvertible {
    /// The key as lowercase hex. A public key identifies a person: log it only with `redacted:`.
    public var description: String {
        hexEncodedString()
    }
}

extension PublicKey: Codable {
    /// Reads a public key from its hex string.
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        try self.init(hexEncoded: text)
    }

    /// Writes the key as its lowercase hex string.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexEncodedString())
    }
}
