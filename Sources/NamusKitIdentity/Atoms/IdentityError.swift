/// The errors this kit throws.
///
/// Keys, signatures, fingerprints, sealing and opening throw only these, as typed throws. Operations on an
/// ``IdentityStore`` can also rethrow the secret store's own errors, for example while a keychain is locked.
public enum IdentityError: Error, Equatable, Sendable {
    /// The bytes or text don't hold a key of the expected kind.
    ///
    /// The length is wrong, the text isn't unpadded base64url, or the key is one no honest party makes: an encoding
    /// that isn't canonical, or a point of small order, with which shared secrets are predictable or one signature
    /// verifies many messages.
    case invalidKey

    /// The bytes or text don't hold a signature. Signatures are exactly 64 bytes.
    case invalidSignature

    /// The bytes or text don't hold a fingerprint: 32 bytes, or 64 hexadecimal digits.
    case invalidFingerprint

    /// The data doesn't start with a format version this kit reads.
    ///
    /// Sealed data, public identities and stored identities start with a version byte, and any other first byte gives
    /// this error. So it doesn't prove the data is newer: a newer version of this kit may have written it, or it isn't
    /// this kind of data at all, such as a verifying key pasted where a public identity belongs, another app's QR code,
    /// or a damaged first byte. Ask the person to update only when something else agrees, such as a version the other
    /// side announced.
    case unsupportedVersion

    /// The data isn't sealed data this kit reads: it's too short, or what it holds doesn't parse.
    case malformedSealedData

    /// Stored data doesn't parse: a stored identity or the store's list of names is damaged.
    case malformedStoredData

    /// The sealed data didn't authenticate: it was changed, it was sealed for another key, the associated data
    /// differs, or a signed message's signature doesn't match its sender and its recipient.
    case authenticationFailed

    /// CryptoKit couldn't sign the message. Not expected with a valid key.
    case signingFailed

    /// CryptoKit couldn't seal the message. Not expected with a valid key.
    case sealingFailed

    /// The store holds no identity under the name.
    case notFound

    /// The store already holds an identity under the name.
    case alreadyExists
}
