import Foundation

/// HChaCha20 (draft-irtf-cfrg-xchacha, section 2.2): a 32-byte subkey from a 32-byte key and a 16-byte nonce.
///
/// It runs ``ChaCha20``'s rounds over the key and the nonce, then keeps the state's first and last rows, without
/// adding the input back. ``XChaCha20Poly1305`` seals under the subkey, which is what makes its 24-byte nonce safe to
/// pick at random.
enum HChaCha20 {
    /// The subkey for `key` (32 bytes) and `nonce` (16 bytes).
    static func subkey(key: some DataProtocol, nonce: some DataProtocol) -> Data {
        precondition(key.count == 32 && nonce.count == 16, "HChaCha20 takes a 32-byte key and a 16-byte nonce")
        var state = ChaCha20.constants + ChaCha20.words(Array(key)) + ChaCha20.words(Array(nonce))
        ChaCha20.permute(&state)
        return ChaCha20.bytes(state[0 ..< 4] + state[12 ..< 16])
    }
}
