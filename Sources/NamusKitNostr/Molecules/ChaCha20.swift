import Foundation

/// The ChaCha20 stream cipher (RFC 8439, section 2.4) with a 32-byte key and a 12-byte nonce.
///
/// CryptoKit offers ChaCha20 only inside ChaCha20-Poly1305; NIP-44 uses the bare cipher, counting blocks from 0, and
/// authenticates with HMAC-SHA256 instead.
struct ChaCha20 {
    /// "expand 32-byte k", the first four words of every block's state.
    private static let constants: [UInt32] = [0x6170_7865, 0x3320_646e, 0x7962_2d32, 0x6b20_6574]

    private let key: [UInt32]
    private let nonce: [UInt32]

    /// A cipher for `key` (32 bytes) and `nonce` (12 bytes).
    init(key: some DataProtocol, nonce: some DataProtocol) {
        precondition(key.count == 32 && nonce.count == 12, "ChaCha20 takes a 32-byte key and a 12-byte nonce")
        self.key = Self.words(Array(key))
        self.nonce = Self.words(Array(nonce))
    }

    /// `data` combined with the key stream from block `counter` on. Encrypting and decrypting are the same.
    func apply(to data: some DataProtocol, counter: UInt32 = 0) -> Data {
        var bytes = Array(data)
        var counter = counter
        var offset = 0
        while offset < bytes.count {
            let stream = block(counter)
            for index in 0..<min(64, bytes.count - offset) {
                bytes[offset + index] ^= UInt8(truncatingIfNeeded: stream[index / 4] >> (8 * UInt32(index % 4)))
            }
            offset += 64
            counter &+= 1
        }
        return Data(bytes)
    }

    /// The 16 words of key stream for block `counter`.
    private func block(_ counter: UInt32) -> [UInt32] {
        let input = Self.constants + key + [counter] + nonce
        var state = input
        for _ in 0..<10 {
            Self.quarterRound(&state, 0, 4, 8, 12)
            Self.quarterRound(&state, 1, 5, 9, 13)
            Self.quarterRound(&state, 2, 6, 10, 14)
            Self.quarterRound(&state, 3, 7, 11, 15)
            Self.quarterRound(&state, 0, 5, 10, 15)
            Self.quarterRound(&state, 1, 6, 11, 12)
            Self.quarterRound(&state, 2, 7, 8, 13)
            Self.quarterRound(&state, 3, 4, 9, 14)
        }
        for index in 0..<16 {
            state[index] &+= input[index]
        }
        return state
    }

    /// RFC 8439's quarter round on four words of the state, named as the RFC names them: a, b, c and d.
    private static func quarterRound(
        _ state: inout [UInt32],
        _ first: Int,
        _ second: Int,
        _ third: Int,
        _ fourth: Int
    ) {
        state[first] &+= state[second]
        state[fourth] = (state[fourth] ^ state[first]).rotatedLeft(by: 16)
        state[third] &+= state[fourth]
        state[second] = (state[second] ^ state[third]).rotatedLeft(by: 12)
        state[first] &+= state[second]
        state[fourth] = (state[fourth] ^ state[first]).rotatedLeft(by: 8)
        state[third] &+= state[fourth]
        state[second] = (state[second] ^ state[third]).rotatedLeft(by: 7)
    }

    /// `bytes`, whose count is a multiple of four, as little-endian words.
    private static func words(_ bytes: [UInt8]) -> [UInt32] {
        stride(from: 0, to: bytes.count, by: 4).map { start in
            (0..<4).reduce(UInt32(0)) { word, index in word | UInt32(bytes[start + index]) << (8 * UInt32(index)) }
        }
    }
}

private extension UInt32 {
    func rotatedLeft(by count: UInt32) -> UInt32 {
        (self << count) | (self >> (32 - count))
    }
}
