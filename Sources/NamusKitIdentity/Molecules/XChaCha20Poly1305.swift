import CryptoKit
import Foundation

/// XChaCha20-Poly1305 (draft-irtf-cfrg-xchacha, section 2.3): ChaCha20-Poly1305 with a 24-byte nonce, which is long
/// enough to pick at random for every message.
///
/// ``HChaCha20`` turns the key and the nonce's first 16 bytes into a subkey, and CryptoKit's ChaChaPoly seals under it
/// with a 12-byte nonce of 4 zero bytes and the nonce's last 8. Sealed data is the ciphertext followed by the 16-byte
/// tag.
enum XChaCha20Poly1305 {
    /// The length of a nonce, in bytes.
    static let nonceByteCount = 24
    /// The length of the tag after the ciphertext, in bytes.
    static let tagByteCount = 16

    /// `message` sealed under `key` (32 bytes) and `nonce` (24 bytes), bound to `associatedData`: the ciphertext, then
    /// the tag.
    ///
    /// - Throws: ``IdentityError/sealingFailed`` if CryptoKit can't seal, which isn't expected.
    static func seal(
        _ message: some DataProtocol,
        key: Data,
        nonce: Data,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        let subkey = Self.subkey(key: key, nonce: nonce)
        do {
            let box = try ChaChaPoly.seal(
                message,
                using: subkey,
                nonce: chachaNonce(nonce),
                authenticating: associatedData
            )
            return box.ciphertext + box.tag
        } catch {
            throw .sealingFailed
        }
    }

    /// The message in `sealed`, the ciphertext then the tag, sealed under `key` and `nonce` and bound to
    /// `associatedData`.
    ///
    /// - Throws: ``IdentityError/malformedSealedData`` if it's shorter than a tag, and
    ///   ``IdentityError/authenticationFailed`` if it was changed, or sealed under another key or nonce, or bound to
    ///   other associated data.
    static func open(
        _ sealed: Data,
        key: Data,
        nonce: Data,
        authenticating associatedData: some DataProtocol
    ) throws(IdentityError) -> Data {
        guard sealed.count >= tagByteCount else { throw .malformedSealedData }
        let subkey = Self.subkey(key: key, nonce: nonce)
        do {
            let box = try ChaChaPoly.SealedBox(
                nonce: chachaNonce(nonce),
                ciphertext: sealed.dropLast(tagByteCount),
                tag: sealed.suffix(tagByteCount)
            )
            return try ChaChaPoly.open(box, using: subkey, authenticating: associatedData)
        } catch {
            throw .authenticationFailed
        }
    }

    /// The subkey HChaCha20 makes from `key` and the nonce's first 16 bytes.
    private static func subkey(key: Data, nonce: Data) -> SymmetricKey {
        precondition(key.count == 32 && nonce.count == nonceByteCount, "XChaCha20 takes a 32-byte key, a 24-byte nonce")
        return SymmetricKey(data: HChaCha20.subkey(key: key, nonce: nonce.prefix(16)))
    }

    /// ChaChaPoly's nonce: 4 zero bytes, then the nonce's last 8.
    private static func chachaNonce(_ nonce: Data) throws -> ChaChaPoly.Nonce {
        try ChaChaPoly.Nonce(data: Data(count: 4) + nonce.suffix(8))
    }
}
