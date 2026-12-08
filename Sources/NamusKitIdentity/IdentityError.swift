/// The errors this kit throws.
///
/// Operations on an ``IdentityStore`` can also rethrow the secret store's own errors, for example while a keychain is
/// locked.
public enum IdentityError: Error, Equatable, Sendable {
    /// The bytes or text don't hold a key of the expected kind.
    ///
    /// The length is wrong, the text isn't unpadded base64url, or the key is one no honest party makes: an agreement
    /// key that isn't canonical or has small order, so that any shared secret with it is predictable.
    case invalidKey

    /// The bytes or text don't hold a signature. Signatures are exactly 64 bytes.
    case invalidSignature

    /// The bytes or text don't hold a fingerprint: 32 bytes, or 64 hexadecimal digits.
    case invalidFingerprint

    /// The data isn't sealed data this kit reads: it's too short, or it starts with an unknown format version.
    case malformedSealedData

    /// The sealed data didn't authenticate: it was changed, it was sealed for another key, or the associated data
    /// differs.
    case authenticationFailed

    /// CryptoKit couldn't sign the message. Not expected with a valid key.
    case signingFailed

    /// CryptoKit couldn't seal the message. Not expected with a valid key.
    case sealingFailed

    /// The store holds no identity under the name.
    case identityNotFound

    /// The store already holds an identity under the name.
    case identityAlreadyExists

    /// Stored data can't be read: it's damaged, or a newer version of this kit wrote it.
    case unreadableStoredData
}
