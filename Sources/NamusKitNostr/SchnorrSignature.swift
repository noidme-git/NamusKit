import Foundation
import NamusKitWire

/// A 64-byte BIP-340 Schnorr signature over secp256k1, as events carry it.
///
/// Make one with ``PrivateKey/signature(for:)``, check one with ``PublicKey/isValidSignature(_:for:)``. Its `Codable`
/// form is the lowercase hex string the protocol uses.
public struct SchnorrSignature: Sendable, Hashable {
    static let byteCount = 64

    /// The signature's 64 bytes.
    public let rawRepresentation: Data

    /// Reads a signature from its 64 bytes.
    ///
    /// - Throws: ``NostrError/invalidSignature`` if there aren't 64 bytes.
    public init(rawRepresentation: some DataProtocol) throws(NostrError) {
        let bytes = Data(rawRepresentation)
        guard bytes.count == Self.byteCount else { throw .invalidSignature }
        self.rawRepresentation = bytes
    }

    /// Reads a signature from its 128 lowercase hex digits, the form events carry.
    ///
    /// - Throws: ``NostrError/invalidSignature`` if the text isn't 128 lowercase hex digits.
    public init(hexEncoded text: some StringProtocol) throws(NostrError) {
        guard let bytes = LowercaseHex.decode(text, byteCount: Self.byteCount) else { throw .invalidSignature }
        try self.init(rawRepresentation: bytes)
    }

    /// The signature as 128 lowercase hex digits.
    public func hexEncodedString() -> String {
        Hex.encode(rawRepresentation)
    }
}

extension SchnorrSignature: CustomStringConvertible {
    /// The signature as lowercase hex.
    public var description: String {
        hexEncodedString()
    }
}

extension SchnorrSignature: Codable {
    /// Reads a signature from its hex string.
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        try self.init(hexEncoded: text)
    }

    /// Writes the signature as its lowercase hex string.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexEncodedString())
    }
}
