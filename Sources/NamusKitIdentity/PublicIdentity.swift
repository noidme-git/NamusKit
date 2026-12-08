import Foundation

/// The public half of an ``Identity``: what others need to check its signatures, seal messages to it and tell it
/// apart from other identities.
///
/// Share it freely. Its raw form is the verifying key's 32 bytes followed by the agreement key's 32 bytes; its text
/// form is that in unpadded base64url, and its `Codable` form is an object with both keys as base64url strings.
///
/// ```swift
/// let sealed = try contact.agreementKey.seal(message)
/// let isAuthentic = contact.verifyingKey.isValidSignature(signature, for: message)
/// ```
public struct PublicIdentity: Sendable, Hashable, Codable {
    /// The key that checks this identity's signatures.
    public let verifyingKey: VerifyingKey

    /// The key messages are sealed to and shared keys are agreed with.
    public let agreementKey: PublicAgreementKey

    /// Creates a public identity from its two public keys.
    public init(verifyingKey: VerifyingKey, agreementKey: PublicAgreementKey) {
        self.verifyingKey = verifyingKey
        self.agreementKey = agreementKey
    }

    /// Creates a public identity from its 64 raw bytes: the verifying key, then the agreement key.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 64 bytes or either half isn't a valid key.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Array($0) }
        guard bytes.count == 64 else { throw IdentityError.invalidKey }
        try self.init(
            verifyingKey: VerifyingKey(rawRepresentation: bytes[..<32]),
            agreementKey: PublicAgreementKey(rawRepresentation: bytes[32...])
        )
    }

    /// Creates a public identity from its unpadded base64url text, the form ``base64URLEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if the text isn't canonical unpadded base64url of a valid public
    ///   identity.
    public init(base64URLEncoded text: String) throws(IdentityError) {
        try self.init(base64URLText: text)
    }

    /// The 64 raw bytes: the verifying key, then the agreement key.
    public var rawRepresentation: Data {
        verifyingKey.rawRepresentation + agreementKey.rawRepresentation
    }

    /// The 64 raw bytes as unpadded base64url text, 86 characters long, for links and QR codes.
    public func base64URLEncodedString() -> String {
        base64URLText
    }

    /// The fingerprint that tells this identity apart; it covers both keys.
    public var fingerprint: Fingerprint {
        Fingerprint(self)
    }
}

extension PublicIdentity: Base64URLRepresentable {
    static var invalidValueError: IdentityError { .invalidKey }
}
