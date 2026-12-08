import Foundation

// Sealing between identities. The sender signs the message for one recipient, then seals the message, the signature
// and its own public identity to the recipient's agreement key, in the HPKE framing of SealedMessageFormat. Only the
// recipient can open it, and opening proves who sealed it for them.

extension Identity {
    /// Seals `message` to `recipient` and signs it, so only the recipient can open it and opening proves this identity
    /// sealed it for them.
    ///
    /// The signature covers the message, the associated data, this identity and the recipient, so a recipient can't
    /// pass the message on to someone else as if this identity had sent it to them. The sealed data hides who sealed
    /// it from everyone but the recipient. Each call uses a fresh ephemeral key, so sealing the same message twice
    /// gives different data.
    ///
    /// The recipient keeps the signature, so they can show others that this identity sealed the message to them. When
    /// the sender must be able to deny it, seal with keys from ``sharedKeys(with:info:)`` instead. A copy of the sealed
    /// data can arrive more than once; an app that mustn't act on a message twice checks an identifier inside it.
    ///
    /// - Parameters:
    ///   - message: The data to seal.
    ///   - recipient: The public identity of the one who can open it.
    ///   - associatedData: Data the sealed message is bound to but doesn't carry, such as a header sent alongside;
    ///     opening needs the same bytes. Empty by default.
    /// - Returns: The sealed data, 178 bytes longer than `message`.
    /// - Throws: ``IdentityError/signingFailed`` or ``IdentityError/sealingFailed`` if CryptoKit can't sign or seal,
    ///   which isn't expected.
    public func seal(
        _ message: some DataProtocol,
        to recipient: PublicIdentity,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> Data {
        let message = Data(message)
        let associatedData = Data(associatedData)
        let signature = try signingKey.signature(for: SignedMessageFormat.signedBytes(
            of: message,
            authenticating: associatedData,
            from: fingerprint,
            to: recipient.fingerprint
        ))
        var content = publicIdentity.rawRepresentation
        content.append(signature.rawRepresentation)
        content.append(message)
        return try SealedMessageFormat.signed.seal(content, to: recipient.agreementKey.key, authenticating: associatedData)
    }

    /// Opens data another identity sealed to this one with ``seal(_:to:authenticating:)``, and returns the message with
    /// the identity that sealed it.
    ///
    /// It opens only if the sender's signature covers this message, this associated data and this identity as the
    /// recipient. Check `sender` against the identity you expect, for example by its fingerprint, before acting on the
    /// message.
    ///
    /// - Parameters:
    ///   - sealedData: The sealed data.
    ///   - associatedData: The same associated data it was sealed with. Empty by default.
    /// - Returns: The message, and the public identity that sealed it.
    /// - Throws: ``IdentityError/unsupportedVersion`` if the data starts with a format version this kit doesn't read,
    ///   ``IdentityError/malformedSealedData`` if it's too short or what it holds doesn't parse, and
    ///   ``IdentityError/authenticationFailed`` if it was changed, sealed to another identity, bound to other
    ///   associated data, or signed for another recipient.
    public func open(
        _ sealedData: some DataProtocol,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> (message: Data, sender: PublicIdentity) {
        let associatedData = Data(associatedData)
        let content = try SealedMessageFormat.signed.open(sealedData, with: agreementKey.key, authenticating: associatedData)
        let (sender, signature, message) = try SignedMessageFormat.parts(of: content)
        let signedBytes = SignedMessageFormat.signedBytes(
            of: message,
            authenticating: associatedData,
            from: sender.fingerprint,
            to: fingerprint
        )
        guard sender.verifyingKey.isValidSignature(signature, for: signedBytes) else {
            throw .authenticationFailed
        }
        return (message, sender)
    }
}

/// What a signed message holds inside its HPKE ciphertext: the sender's public identity (65 bytes), the sender's
/// 64-byte signature, then the message.
///
/// The signature covers the ASCII label `signed-message-v1`, the sender's fingerprint, the recipient's fingerprint,
/// the associated data's length as an 8-byte big-endian integer, the associated data, then the message. Fixed-size
/// fields and the length keep every split of those bytes unambiguous.
enum SignedMessageFormat {
    static let label = Data("signed-message-v1".utf8)

    /// The bytes before the message: the sender's public identity and its signature.
    static let headerByteCount = PublicIdentity.byteCount + Signature.byteCount

    /// The bytes the sender signs.
    static func signedBytes(
        of message: Data,
        authenticating associatedData: Data,
        from sender: Fingerprint,
        to recipient: Fingerprint
    ) -> Data {
        var bytes = label
        bytes.append(sender.rawRepresentation)
        bytes.append(recipient.rawRepresentation)
        withUnsafeBytes(of: UInt64(associatedData.count).bigEndian) { bytes.append(contentsOf: $0) }
        bytes.append(associatedData)
        bytes.append(message)
        return bytes
    }

    /// The sender, the signature and the message in opened content.
    static func parts(of content: Data) throws(IdentityError)
        -> (sender: PublicIdentity, signature: Signature, message: Data) {
        guard content.count >= headerByteCount else { throw .malformedSealedData }
        do {
            let sender = try PublicIdentity(rawRepresentation: content.prefix(PublicIdentity.byteCount))
            let signature = try Signature(
                rawRepresentation: content.dropFirst(PublicIdentity.byteCount).prefix(Signature.byteCount)
            )
            return (sender, signature, Data(content.dropFirst(headerByteCount)))
        } catch {
            throw .malformedSealedData
        }
    }
}
