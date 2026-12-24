import CryptoKit
import Foundation
import NamusKitNotifications

/// A push relay's side of a pass, written from the format, not from the kit's code: it opens the passes the kit seals
/// and reads their fields, as a relay does.
///
///     sealed:  key ID (1) | encapsulated key (32) | HPKE ciphertext and tag (272); 305 bytes; no aad; info: the label
///     inside:  version 1 | classes (1) | made at (8) | soft end (8) | audience (8) | install key (32) |
///              for one person: VoIP token (a length byte, then up to 96)
///              for anyone: 0xFF | bound key (32) | app ID (64: a name of 1 to 64 bytes, then zeros)
///              | alert token (a length byte, then up to 96) | zeros; 256 bytes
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
        /// The key a public pass is bound to; nil for a pass made for one person.
        let boundKey: Data?
        /// The app's ID a public pass carries, without its zeros; nil for a pass made for one person.
        let appID: Data?
        /// The whole 256 bytes inside.
        let plaintext: Data
    }

    /// Opens a sealed pass under `label`, by default the server's own pass label, and reads it as a relay does: 305
    /// bytes, a key the server holds, version 1, tokens of at most 96 bytes, and zeros after the second. A public pass,
    /// 0xFF where the VoIP token's length goes, carries a bound key, an app ID of 1 to 64 bytes and an alert token.
    func openPass(_ sealed: Data, label: Data? = nil) throws(Refusal) -> OpenedPass {
        let label = label ?? labels.pass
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
        return try Self.read(plaintext, keyID: bytes[0])
    }

    /// Reads the 256 bytes inside a pass sealed to the key named `keyID`.
    private static func read(_ plaintext: Data, keyID: UInt8) throws(Refusal) -> OpenedPass {
        let inside = [UInt8](plaintext)
        guard inside.count == 256 else { throw .size }
        guard inside[0] == 1 else { throw .version }
        func integer(_ range: Range<Int>) -> Int64 {
            Int64(bitPattern: inside[range].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        }
        var offset = 58
        var boundKey: Data?
        var appID: Data?
        var tokens: [Data] = []
        if inside[offset] == 0xFF {
            boundKey = Data(inside[59..<91])
            let name = inside[91..<155].prefix { $0 != 0 }
            guard !name.isEmpty, inside[(91 + name.count)..<155].allSatisfy({ $0 == 0 }) else { throw .padding }
            appID = Data(name)
            tokens.append(Data())
            offset = 155
        }
        while tokens.count < 2 {
            let count = Int(inside[offset])
            guard count <= 96 else { throw .padding }
            tokens.append(Data(inside[(offset + 1)..<(offset + 1 + count)]))
            offset += 1 + count
        }
        guard inside[offset...].allSatisfy({ $0 == 0 }) else { throw .padding }
        return OpenedPass(
            keyID: keyID,
            version: inside[0],
            classes: inside[1],
            madeAt: integer(2..<10),
            softEnd: integer(10..<18),
            audience: Data(inside[18..<26]),
            installKey: Data(inside[26..<58]),
            voipToken: tokens[0],
            alertToken: tokens[1],
            boundKey: boundKey,
            appID: appID,
            plaintext: plaintext
        )
    }
}
