import Foundation

/// Seals a secret with a passphrase, and opens it again: for a backup a person can carry, such as a key written down
/// or kept in a file, that's safe while the passphrase is strong.
///
/// The passphrase is normalised to Unicode's NFKC, so a passphrase typed on another keyboard, with its accents
/// composed another way, opens what this one sealed. scrypt (RFC 7914, with r = 8 and p = 1) derives a 32-byte key
/// from it and a random 16-byte salt at the ``PassphraseStrength`` given, and XChaCha20-Poly1305 seals the secret under
/// that key with a random 24-byte nonce, bound to the associated data.
///
/// ```swift
/// let sealed = try await PassphraseSealing.seal(key.rawRepresentation, passphrase: passphrase)
/// // Later, or on another device:
/// let opened = try await PassphraseSealing.open(sealed, passphrase: passphrase)
/// ```
///
/// Both run off the caller's actor, take the strength's memory (64 MiB at ``PassphraseStrength/standard``) and about
/// as long as one guess at the passphrase does, and stop with ``IdentityError/cancelled`` when their task is
/// cancelled. Never call them in a notification service extension: its memory limit is far below 64 MiB, and the
/// system would end it. Opening refuses a secret sealed at more than the strength it allows before it does any work,
/// so sealed data from elsewhere can't make it take gigabytes.
///
/// Neither logs: what fails is thrown as an ``IdentityError``, which the caller's log writes by its name alone.
public enum PassphraseSealing {
    /// The length of the random salt each seal picks, in bytes.
    static let saltByteCount = 16

    /// `secret`, sealed with `passphrase` at `strength`.
    ///
    /// - Parameters:
    ///   - secret: The secret to seal, such as a private key's bytes.
    ///   - passphrase: The passphrase, in any Unicode form.
    ///   - strength: How much work opening takes, ``PassphraseStrength/standard`` by default.
    ///   - associatedData: Data the sealed secret is bound to and carries in the clear, such as a format version;
    ///     empty by default.
    /// - Returns: The sealed secret, whose ciphertext is 16 bytes longer than `secret`.
    /// - Throws: ``IdentityError/cancelled`` if the task is cancelled first, and ``IdentityError/sealingFailed`` if
    ///   CryptoKit can't seal, which isn't expected.
    @concurrent
    public static func seal(
        _ secret: Data,
        passphrase: String,
        strength: PassphraseStrength = .standard,
        associatedData: Data = Data()
    ) async throws(IdentityError) -> SealedSecret {
        let salt = randomBytes(saltByteCount)
        let nonce = randomBytes(XChaCha20Poly1305.nonceByteCount)
        let key = try Scrypt.deriveKey(from: normalized(passphrase), salt: salt, logN: strength.logN)
        let ciphertext = try XChaCha20Poly1305.seal(secret, key: key, nonce: nonce, authenticating: associatedData)
        return SealedSecret(
            logN: strength.logN,
            salt: salt,
            nonce: nonce,
            associatedData: associatedData,
            ciphertext: ciphertext
        )
    }

    /// The secret in `sealed`, opened with `passphrase`.
    ///
    /// - Parameters:
    ///   - sealed: The sealed secret.
    ///   - passphrase: The passphrase it was sealed with, in any Unicode form.
    ///   - maximumStrength: The most work to take on: a secret sealed at a higher strength isn't opened.
    ///     ``PassphraseStrength/strong`` by default.
    /// - Returns: The secret.
    /// - Throws: ``IdentityError/strengthAboveLimit`` if it was sealed at a higher strength than `maximumStrength`,
    ///   ``IdentityError/malformedSealedData`` if its strength is 0, its nonce isn't 24 bytes, or its ciphertext is
    ///   shorter than a tag, all before any work; ``IdentityError/cancelled`` if the task is cancelled first; and
    ///   ``IdentityError/authenticationFailed`` if the passphrase is wrong, or a part was changed.
    @concurrent
    public static func open(
        _ sealed: SealedSecret,
        passphrase: String,
        maximumStrength: PassphraseStrength = .strong
    ) async throws(IdentityError) -> Data {
        guard sealed.logN <= maximumStrength.logN else { throw .strengthAboveLimit }
        guard sealed.logN >= 1, sealed.nonce.count == XChaCha20Poly1305.nonceByteCount,
              sealed.ciphertext.count >= XChaCha20Poly1305.tagByteCount else {
            throw .malformedSealedData
        }
        let key = try Scrypt.deriveKey(from: normalized(passphrase), salt: sealed.salt, logN: sealed.logN)
        return try XChaCha20Poly1305.open(
            sealed.ciphertext,
            key: key,
            nonce: sealed.nonce,
            authenticating: sealed.associatedData
        )
    }

    /// `passphrase` in NFKC, as UTF-8.
    private static func normalized(_ passphrase: String) -> Data {
        Data(passphrase.precomposedStringWithCompatibilityMapping.utf8)
    }

    private static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0 ..< count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}
