import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitWire

/// A push pass's format 1: the 256 bytes a push relay reads, and how they're sealed to its key.
///
/// ```
/// inside   version 1 (1) | classes (1) | made at (8) | soft end (8) | audience (8) | install key (32) |
///          for one person: VoIP token (a length byte, then up to 96)
///          for anyone:     0xFF (1) | bound key (32) | app ID (64: its bytes, then zeros)
///          | alert token (a length byte, then up to 96) | zeros                                256 bytes
///          times are whole seconds since 1970, big-endian; at most 252 bytes are used
/// sealed   key ID (1) | encapsulated key (32) | ciphertext and tag (272)                    305 bytes
///          single-shot HPKE (RFC 9180) base mode: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, ChaCha20-Poly1305
///          info: the pass label; no associated data
/// ```
///
/// A pass made for one person carries the device's VoIP token, so they may ring it. A public pass, which anyone may
/// wake the device with, never rings: in the 97 bytes of the VoIP token it carries the public flag, 0xFF, which no
/// token's length is, the key it's bound to, which a push through it proves a write to, and the app's ID, which tells a
/// relay that serves several apps whose pass it is. A relay that reads only passes made for one person refuses it, as
/// it refuses a token longer than 96 bytes.
///
/// The first byte of a sealed pass names the relay's key it's sealed to, not a version: the version is inside, where
/// only the relay reads it. The label comes from the app, so the kit holds none of its own.
///
/// Pure value code: it doesn't log, and the pass book that uses it does.
struct PushPassLayout: Sendable {
    /// Why a pass couldn't be made.
    enum LayoutError: Error, Equatable {
        /// A token is longer than ``maximumTokenByteCount``.
        case tokenTooLong
        /// The pass would carry no token at all, so it couldn't wake anything.
        case noToken
        /// CryptoKit couldn't seal it, which isn't expected.
        case sealingFailed
    }

    /// What a pass carries.
    struct Contents: Sendable, Equatable {
        /// The classes of push the pass allows.
        var classes: PushClasses
        /// When the pass was made, in whole seconds since 1970.
        var madeAt: Int64
        /// When it stops carrying every class it allows, in whole seconds since 1970.
        var softEnd: Int64
        /// Whom it's made for.
        var audience: PassAudience
        /// The public half of the install key, which signs the install's lines on the relay.
        var installKey: VerifyingKey
        /// Who may wake the device with it.
        var holder: Holder
        /// The device's alert push token, empty for none.
        var alertToken: Data
    }

    /// Who may wake the device with a pass, as the 97 bytes after the install key say.
    enum Holder: Sendable, Equatable {
        /// The one person the pass is made for, who may ring the device: the device's VoIP push token, empty for
        /// none.
        case person(voipToken: Data)
        /// Anyone who proves a write to `boundKey`, the 32 bytes of a key: a public pass, which never rings, for the
        /// app the relay knows as `appID`, 1 to 64 bytes with no zero among them.
        case anyone(boundKey: Data, appID: Data)
    }

    /// The format's version, the first byte inside every pass.
    static let version: UInt8 = 1
    /// The size of what's inside a pass.
    static let plaintextByteCount = 256
    /// The size of a sealed pass: the key ID, the encapsulated key, the ciphertext and its tag.
    static let sealedByteCount = 1 + 32 + plaintextByteCount + 16
    /// The longest token a pass carries.
    static let maximumTokenByteCount = 96
    /// The byte a public pass has where a pass made for one person has its VoIP token's length.
    static let publicFlag: UInt8 = 0xFF
    /// The size of the key a public pass is bound to.
    static let boundKeyByteCount = 32
    /// The space a public pass gives the app's ID: the longest ID it carries.
    static let appIDByteCount = 64
    static let ciphersuite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    /// The HPKE info every pass is sealed with, as the relay opens passes.
    let label: Data

    /// Makes `contents` into a pass sealed to `serverKey`, with a fresh encapsulated key each time.
    ///
    /// - Throws: ``LayoutError`` saying why it can't be made.
    func seal(_ contents: Contents, to serverKey: PushServerKey) throws(LayoutError) -> Data {
        let recipient: Curve25519.KeyAgreement.PublicKey
        do {
            recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverKey.key.rawRepresentation)
        } catch {
            throw .sealingFailed
        }
        return try seal(contents, keyID: serverKey.id, to: recipient)
    }

    /// Makes `contents` into a pass sealed to `recipient`, the relay's key named `keyID`, as CryptoKit takes it.
    ///
    /// CryptoKit makes the pass's encapsulated key from the recipient key's type: X25519's own, which every pass uses,
    /// makes a fresh one each time. The relay vectors pass a type that pins it, so their bytes are the same on every
    /// run; nothing else does.
    ///
    /// - Throws: ``LayoutError`` saying why it can't be made.
    func seal<Recipient: HPKEDiffieHellmanPublicKey>(
        _ contents: Contents,
        keyID: UInt8,
        to recipient: Recipient
    ) throws(LayoutError) -> Data {
        let plaintext = try Self.plaintext(of: contents)
        do {
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: Self.ciphersuite, info: label)
            var sealed = Data([keyID])
            sealed.reserveCapacity(Self.sealedByteCount)
            sealed.append(sender.encapsulatedKey)
            sealed.append(try sender.seal(plaintext))
            guard sealed.count == Self.sealedByteCount else { throw LayoutError.sealingFailed }
            return sealed
        } catch {
            throw .sealingFailed
        }
    }

    /// The 256 bytes inside a pass that carries `contents`.
    ///
    /// - Throws: ``LayoutError/tokenTooLong``, or ``LayoutError/noToken`` for a pass with no token, or a public pass
    ///   with no alert token.
    /// - Precondition: A public pass's bound key is 32 bytes, and its app's ID 1 to 64 bytes with no zero.
    static func plaintext(of contents: Contents) throws(LayoutError) -> Data {
        let alertToken = contents.alertToken
        let voipToken: Data
        switch contents.holder {
        case .person(let token):
            voipToken = token
            guard !voipToken.isEmpty || !alertToken.isEmpty else { throw .noToken }
        case .anyone(let boundKey, let appID):
            precondition(boundKey.count == boundKeyByteCount, "A public pass is bound to a key of 32 bytes.")
            precondition(
                (1...appIDByteCount).contains(appID.count) && !appID.contains(0),
                "A public pass carries an app ID of 1 to 64 bytes with no zero."
            )
            voipToken = Data()
            guard !alertToken.isEmpty else { throw .noToken }
        }
        guard voipToken.count <= maximumTokenByteCount, alertToken.count <= maximumTokenByteCount else {
            throw .tokenTooLong
        }
        var writer = ByteWriter(capacity: plaintextByteCount)
        writer.write(version)
        writer.write(contents.classes.rawValue)
        writer.write(UInt64(bitPattern: contents.madeAt))
        writer.write(UInt64(bitPattern: contents.softEnd))
        writer.write(contents.audience.bytes)
        writer.write(contents.installKey.rawRepresentation)
        switch contents.holder {
        case .person:
            writer.write(UInt8(voipToken.count))
            writer.write(voipToken)
        case .anyone(let boundKey, let appID):
            writer.write(publicFlag)
            writer.write(boundKey)
            writer.write(appID)
            writer.write(repeatElement(UInt8(0), count: appIDByteCount - appID.count))
        }
        writer.write(UInt8(alertToken.count))
        writer.write(alertToken)
        writer.write(repeatElement(UInt8(0), count: plaintextByteCount - writer.data.count))
        return writer.data
    }
}
