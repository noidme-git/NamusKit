/// The errors this kit throws.
///
/// Keys, signatures, fingerprints, sealing and opening throw only these, as typed throws. Operations on a
/// ``KeyRing`` can also rethrow the secret store's own errors, for example while a keychain is locked, and the error
/// of its key type's ``StoredKey/generate()``. An ``InstallAttestation``'s proofs can also throw an ``AppAttestError``
/// and the secret store's errors.
///
/// No case carries a value, so a log writes each by its name alone, such as `IdentityError.authenticationFailed`:
/// never a key, a passphrase or a salt.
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
    /// Sealed data, public identities and stored keys start with a version byte, and any other first byte gives
    /// this error. So it doesn't prove the data is newer: a newer version of this kit may have written it, or it isn't
    /// this kind of data at all, such as a verifying key pasted where a public identity belongs, another app's QR code,
    /// or a damaged first byte. Ask the person to update only when something else agrees, such as a version the other
    /// side announced.
    case unsupportedVersion

    /// The data isn't sealed data this kit reads: it's too short, or what it holds doesn't parse.
    ///
    /// A ``SealedSecret`` gives it when its strength is 0, its nonce isn't 24 bytes, or its ciphertext is shorter than
    /// its tag.
    case malformedSealedData

    /// Stored data doesn't parse: a stored key or a ring's list of names is damaged, or the stored key is of
    /// another type.
    case malformedStoredData

    /// The sealed data didn't authenticate: it was changed, it was sealed for another key or with another passphrase,
    /// the associated data differs, or a signed message's signature doesn't match its sender and its recipient.
    case authenticationFailed

    /// CryptoKit couldn't sign the message. Not expected with a valid key.
    case signingFailed

    /// CryptoKit couldn't seal the message. Not expected with a valid key.
    case sealingFailed

    /// The ring holds no key under the name.
    case notFound

    /// The ring already holds a key under the name.
    case alreadyExists

    /// The secret store took a key but held something else when it was read back, so the key isn't stored.
    ///
    /// A store such as the keychain can lose a write, or another process sharing it can write the same item at the
    /// same moment. A ``KeyRing`` reads every key it writes back, and its list of names when a name joins it, and
    /// throws this rather than hand out a key that's gone the next time the app starts, or one its list doesn't name.
    case notSaved

    /// The task was cancelled before the work finished, so it stopped and gave nothing back.
    case cancelled

    /// The secret was sealed at a higher ``PassphraseStrength`` than the caller allows opening it at, so it wasn't
    /// opened: it would take more memory and time than the caller chose to give.
    case strengthAboveLimit
}
