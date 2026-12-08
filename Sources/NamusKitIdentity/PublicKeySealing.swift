import CryptoKit
import Foundation

// Sealing to a public agreement key and opening with its private key, with HPKE (RFC 9180) in base mode:
// DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and ChaCha20-Poly1305. The sender stays anonymous; an identity that must
// prove it sealed a message uses Identity.seal(_:to:authenticating:) instead.

extension PublicAgreementKey {
    /// Seals `message` so only the holder of the matching ``PrivateAgreementKey`` can open it, and nobody can change it
    /// unnoticed.
    ///
    /// Each call uses a fresh ephemeral key, so sealing the same message twice gives different data. The sealed data
    /// doesn't say who sealed it, not even to the recipient. To prove the sender, an identity seals with
    /// ``Identity/seal(_:to:authenticating:)`` instead.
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
        try SealedMessageFormat.anonymous.seal(message, to: key, authenticating: associatedData)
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
        try SealedMessageFormat.anonymous.open(sealedData, with: key, authenticating: associatedData)
    }
}

/// The framing of data sealed to a public agreement key: one format-version byte (1), the 32-byte encapsulated key,
/// then the HPKE ciphertext with its 16-byte tag.
///
/// The HPKE `info` names the format and its version, so data sealed in one format never opens as another.
struct SealedMessageFormat {
    static let version: UInt8 = 1
    static let ciphersuite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    static let encapsulatedKeyByteCount = 32
    static let tagByteCount = 16
    static let minimumByteCount = 1 + encapsulatedKeyByteCount + tagByteCount

    /// Messages whose sender stays anonymous, sealed with ``PublicAgreementKey/seal(_:authenticating:)``.
    static let anonymous = SealedMessageFormat(info: Data("sealed-message-v1".utf8))

    /// Messages an identity signed for its recipient, sealed with ``Identity/seal(_:to:authenticating:)``.
    static let signed = SealedMessageFormat(info: Data("signed-message-v1".utf8))

    /// The HPKE `info`. The kit's formats use the two above; tests also use RFC 9180's.
    let info: Data

    func seal(
        _ message: some DataProtocol,
        to recipientKey: Curve25519.KeyAgreement.PublicKey,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        do {
            var sender = try HPKE.Sender(recipientKey: recipientKey, ciphersuite: Self.ciphersuite, info: info)
            let ciphertext = try sender.seal(message, authenticating: associatedData)
            var sealed = Data([Self.version])
            sealed.reserveCapacity(1 + sender.encapsulatedKey.count + ciphertext.count)
            sealed.append(sender.encapsulatedKey)
            sealed.append(ciphertext)
            return sealed
        } catch {
            throw .sealingFailed
        }
    }

    func open(
        _ sealedData: some DataProtocol,
        with privateKey: Curve25519.KeyAgreement.PrivateKey,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        let sealed = Data(sealedData)
        guard let firstByte = sealed.first else { throw .malformedSealedData }
        guard firstByte == Self.version else { throw .unsupportedVersion }
        guard sealed.count >= Self.minimumByteCount else { throw .malformedSealedData }
        let encapsulatedKey = Data(sealed.dropFirst().prefix(Self.encapsulatedKeyByteCount))
        let ciphertext = Data(sealed.dropFirst(1 + Self.encapsulatedKeyByteCount))
        do {
            var recipient = try HPKE.Recipient(
                privateKey: privateKey,
                ciphersuite: Self.ciphersuite,
                info: info,
                encapsulatedKey: encapsulatedKey
            )
            return try recipient.open(ciphertext, authenticating: associatedData)
        } catch {
            throw .authenticationFailed
        }
    }
}
