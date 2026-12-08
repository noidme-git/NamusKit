import CryptoKit
import Foundation

// Sealing to a public agreement key and opening with its private key, with HPKE (RFC 9180) in base mode:
// DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and ChaCha20-Poly1305. The sender stays anonymous; to prove who sealed
// a message, sign it inside.

extension PublicAgreementKey {
    /// Seals `message` so only the holder of the matching ``PrivateAgreementKey`` can open it, and nobody can change it
    /// unnoticed.
    ///
    /// Each call uses a fresh ephemeral key, so sealing the same message twice gives different data. The sealed data
    /// doesn't say who sealed it.
    ///
    /// - Parameters:
    ///   - message: The data to seal.
    ///   - associatedData: Data the sealed message is bound to but doesn't carry, such as a header sent alongside;
    ///     opening needs the same bytes. Empty by default.
    /// - Returns: The sealed data, 49 bytes longer than `message`.
    /// - Throws: ``IdentityError/sealingFailed`` if CryptoKit can't seal, which isn't expected.
    public func seal(
        _ message: some DataProtocol,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> Data {
        try SealedMessageFormat.seal(message, to: key, info: SealedMessageFormat.info, authenticating: associatedData)
    }
}

extension PrivateAgreementKey {
    /// Opens data sealed to this key's ``publicKey`` with ``PublicAgreementKey/seal(_:authenticating:)``.
    ///
    /// - Parameters:
    ///   - sealedData: The sealed data.
    ///   - associatedData: The same associated data it was sealed with. Empty by default.
    /// - Returns: The original message.
    /// - Throws: ``IdentityError/unsupportedVersion`` if the data starts with a format version this kit doesn't read,
    ///   ``IdentityError/malformedSealedData`` if it's too short, and ``IdentityError/authenticationFailed`` if it was
    ///   changed, sealed to another key, or bound to other associated data.
    public func open(
        _ sealedData: some DataProtocol,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> Data {
        try SealedMessageFormat.open(sealedData, with: key, info: SealedMessageFormat.info, authenticating: associatedData)
    }
}

/// The layout of a sealed message: one format-version byte (1), the 32-byte encapsulated key, then the ciphertext
/// with its 16-byte tag. The HPKE `info` names the format and its version, so a message can't be opened as another
/// format.
enum SealedMessageFormat {
    static let version: UInt8 = 1
    static let info = Data("sealed-message-v1".utf8)
    static let ciphersuite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    static let encapsulatedKeyByteCount = 32
    static let tagByteCount = 16
    static let minimumByteCount = 1 + encapsulatedKeyByteCount + tagByteCount

    /// Seals with the given HPKE `info`; the public API always passes ``info``. Tests pass RFC 9180's.
    static func seal(
        _ message: some DataProtocol,
        to recipientKey: Curve25519.KeyAgreement.PublicKey,
        info: Data,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        do {
            var sender = try HPKE.Sender(recipientKey: recipientKey, ciphersuite: ciphersuite, info: info)
            let ciphertext = try sender.seal(message, authenticating: associatedData)
            var sealed = Data([version])
            sealed.reserveCapacity(1 + sender.encapsulatedKey.count + ciphertext.count)
            sealed.append(sender.encapsulatedKey)
            sealed.append(ciphertext)
            return sealed
        } catch {
            throw IdentityError.sealingFailed
        }
    }

    /// Opens with the given HPKE `info`; the public API always passes ``info``. Tests pass RFC 9180's.
    static func open(
        _ sealedData: some DataProtocol,
        with privateKey: Curve25519.KeyAgreement.PrivateKey,
        info: Data,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        let sealed = Data(sealedData)
        guard let firstByte = sealed.first else { throw .malformedSealedData }
        guard firstByte == version else { throw .unsupportedVersion }
        guard sealed.count >= minimumByteCount else { throw .malformedSealedData }
        let encapsulatedKey = Data(sealed.dropFirst().prefix(encapsulatedKeyByteCount))
        let ciphertext = Data(sealed.dropFirst(1 + encapsulatedKeyByteCount))
        do {
            var recipient = try HPKE.Recipient(
                privateKey: privateKey,
                ciphersuite: ciphersuite,
                info: info,
                encapsulatedKey: encapsulatedKey
            )
            return try recipient.open(ciphertext, authenticating: associatedData)
        } catch {
            throw IdentityError.authenticationFailed
        }
    }
}
