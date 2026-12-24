import CryptoKit
import Foundation
import NamusKitNotifications

/// A push relay's side of a pass, written from the format, not from the kit's code: it opens the passes the kit seals
/// and reads their fields, as a relay does.
///
///     sealed:  key ID (1) | encapsulated key (32) | HPKE ciphertext and tag (272); 305 bytes; no aad; info: the label
///     inside:  version 1 | classes (1) | made at (8) | soft end (8) | audience (8) | install key (32) |
///              VoIP token (a length byte, then up to 96) | alert token (the same) | zeros; 256 bytes
extension TestPushServer {
    /// A pass the server opened and read.
    struct OpenedPass: Sendable, Equatable {
        let keyID: UInt8
        let version: UInt8
        let classes: UInt8
        /// Whole seconds since 1970, big-endian on the wire.
        let madeAt: Int64
        let softEnd: Int64
        let audience: Data
        let installKey: Data
        let voipToken: Data
        let alertToken: Data
        /// The whole 256 bytes inside.
        let plaintext: Data
    }

    /// The label the tests seal passes under: no relay uses it.
    static let passLabel = Data("example-push/v1/pass".utf8)

    /// Opens a sealed pass under `label` and reads it as a relay does: 305 bytes, a key the server holds, version 1,
    /// tokens of at most 96 bytes, and zeros after the second.
    func openPass(_ sealed: Data, label: Data = Self.passLabel) throws(Refusal) -> OpenedPass {
        let bytes = [UInt8](sealed)
        guard bytes.count == 305 else { throw .size }
        guard let key = keys[bytes[0]] else { throw .unknownKey }
        let plaintext: Data
        do {
            var recipient = try HPKE.Recipient(
                privateKey: Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key.rawRepresentation),
                ciphersuite: .Curve25519_SHA256_ChachaPoly,
                info: label,
                encapsulatedKey: Data(bytes[1..<33])
            )
            plaintext = try recipient.open(Data(bytes[33...]))
        } catch {
            throw .authentication
        }
        let inside = [UInt8](plaintext)
        guard inside.count == 256 else { throw .size }
        guard inside[0] == 1 else { throw .version }
        func integer(_ range: Range<Int>) -> Int64 {
            Int64(bitPattern: inside[range].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        }
        var offset = 58
        var tokens: [Data] = []
        for _ in 0..<2 {
            let count = Int(inside[offset])
            guard count <= 96 else { throw .padding }
            tokens.append(Data(inside[(offset + 1)..<(offset + 1 + count)]))
            offset += 1 + count
        }
        guard inside[offset...].allSatisfy({ $0 == 0 }) else { throw .padding }
        return OpenedPass(
            keyID: bytes[0],
            version: inside[0],
            classes: inside[1],
            madeAt: integer(2..<10),
            softEnd: integer(10..<18),
            audience: Data(inside[18..<26]),
            installKey: Data(inside[26..<58]),
            voipToken: tokens[0],
            alertToken: tokens[1],
            plaintext: plaintext
        )
    }
}
