import Foundation
import NamusKitWire

/// A public value with a raw binary form whose text form is unpadded base64url: verifying keys, public agreement
/// keys, signatures and public identities. Each conforming type forwards its public text and `Codable` members here,
/// so the rules live in one place.
protocol Base64URLRepresentable {
    init(rawRepresentation: some ContiguousBytes) throws(IdentityError)
    var rawRepresentation: Data { get }

    /// What to throw when bytes or text don't hold this kind of value.
    static var invalidValueError: IdentityError { get }
}

extension Base64URLRepresentable {
    init(base64URLText text: String) throws(IdentityError) {
        let bytes: Data
        do {
            bytes = try Base64URL.decode(text)
        } catch {
            throw Self.invalidValueError
        }
        try self.init(rawRepresentation: bytes)
    }

    var base64URLText: String {
        Base64URL.encode(rawRepresentation)
    }

    /// Decodes the value from a single base64url string.
    init(decodingBase64URLFrom decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        do {
            try self.init(base64URLText: text)
        } catch {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "Not the unpadded base64url form of a \(Self.self).",
                underlyingError: error
            ))
        }
    }

    /// Encodes the value as a single base64url string.
    func encodeBase64URL(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(base64URLText)
    }
}
