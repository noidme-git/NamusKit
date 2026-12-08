import CryptoKit
import Foundation

/// The key two people share for NIP-44 version 2 encryption, which seals and opens the text they send each other.
///
/// Both sides get the same key: each from their own private key and the other's public key, by secp256k1 ECDH and
/// HKDF-SHA256. Sealing pads the text so its length says little, encrypts it with ChaCha20 under keys derived for a
/// random nonce, and authenticates it with HMAC-SHA256; the payload is base64 text, as events carry it.
///
/// ```swift
/// let key = try ConversationKey(privateKey: me, publicKey: friend)
/// let payload = try key.seal("See you at eight")
/// // On the friend's side:
/// let text = try ConversationKey(privateKey: friendsKey, publicKey: me.publicKey).open(payload)
/// ```
///
/// NIP-44 hides what's said, not who says it to whom, nor when; gift wraps (``GiftWrapping``) hide those too. Its
/// description never shows the key.
public struct ConversationKey: Sendable {
    /// The version byte of the payloads this kit seals and opens.
    static let version: UInt8 = 2
    /// The longest text sealed, in bytes of UTF-8.
    static let maximumPlaintextLength = 65_535
    private static let salt = Data("nip44-v2".utf8)

    private let bytes: Data

    /// The key `privateKey` shares with the owner of `publicKey`.
    ///
    /// - Throws: ``NostrError/invalidKey`` if the keys can't agree one, which valid keys always do.
    public init(privateKey: PrivateKey, publicKey: PublicKey) throws(NostrError) {
        let sharedPoint = try privateKey.sharedPoint(with: publicKey)
        let key = HKDF<SHA256>.extract(inputKeyMaterial: SymmetricKey(data: sharedPoint), salt: Self.salt)
        bytes = Data(key)
    }

    /// A conversation key from its 32 bytes, as the specification's test vectors give them.
    init(rawRepresentation: Data) {
        precondition(rawRepresentation.count == 32, "A conversation key has 32 bytes")
        bytes = rawRepresentation
    }

    /// The key's 32 bytes.
    var rawRepresentation: Data {
        bytes
    }

    /// `plaintext`, sealed for this conversation with a random nonce, as base64 text.
    ///
    /// - Throws: ``NostrError/invalidPlaintextLength`` if the text is empty or longer than 65,535 bytes of UTF-8.
    public func seal(_ plaintext: String) throws(NostrError) -> String {
        var generator = SystemRandomNumberGenerator()
        let nonce = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        return try seal(plaintext, nonce: nonce)
    }

    /// `plaintext` sealed with `nonce`, which tests fix to reproduce the specification's vectors. Never reuse a nonce.
    func seal(_ plaintext: String, nonce: Data) throws(NostrError) -> String {
        let text = Data(plaintext.utf8)
        guard (1...Self.maximumPlaintextLength).contains(text.count) else { throw .invalidPlaintextLength }
        let keys = messageKeys(nonce: nonce)
        var padded = Data([UInt8(text.count >> 8), UInt8(text.count & 0xFF)])
        padded.append(text)
        padded.append(Data(count: Self.paddedLength(text.count) - text.count))
        let ciphertext = ChaCha20(key: keys.cipherKey, nonce: keys.cipherNonce).apply(to: padded)
        let mac = HMAC<SHA256>.authenticationCode(for: nonce + ciphertext, using: SymmetricKey(data: keys.macKey))
        return (Data([Self.version]) + nonce + ciphertext + Data(mac)).base64EncodedString()
    }

    /// The text in a payload sealed for this conversation.
    ///
    /// - Throws: ``NostrError/unsupportedVersion`` for a payload of another version, ``NostrError/malformedPayload``
    ///   for one of the wrong size, or not base64, or whose text isn't UTF-8, ``NostrError/authenticationFailed``
    ///   for one that was changed or sealed for another conversation, and ``NostrError/invalidPadding`` for one
    ///   padded wrongly.
    public func open(_ payload: String) throws(NostrError) -> String {
        // "#" marks an encoding that isn't base64, which future versions may use.
        guard let first = payload.first, first != "#" else { throw .unsupportedVersion }
        // The sizes a version 2 payload can have, checked before decoding anything.
        guard (132...87_472).contains(payload.utf8.count),
              let data = Data(base64Encoded: payload),
              (99...65_603).contains(data.count) else {
            throw .malformedPayload
        }
        let bytes = Array(data)
        guard bytes[0] == Self.version else { throw .unsupportedVersion }
        let nonce = Data(bytes[1..<33])
        let ciphertext = Data(bytes[33..<(bytes.count - 32)])
        let mac = Data(bytes[(bytes.count - 32)...])
        let keys = messageKeys(nonce: nonce)
        guard HMAC<SHA256>.isValidAuthenticationCode(
            mac,
            authenticating: nonce + ciphertext,
            using: SymmetricKey(data: keys.macKey)
        ) else {
            throw .authenticationFailed
        }
        let padded = Array(ChaCha20(key: keys.cipherKey, nonce: keys.cipherNonce).apply(to: ciphertext))
        let length = Int(padded[0]) << 8 | Int(padded[1])
        guard length > 0, padded.count == 2 + Self.paddedLength(length) else { throw .invalidPadding }
        guard let text = String(validating: padded[2..<(2 + length)], as: UTF8.self) else { throw .malformedPayload }
        return text
    }

    /// The keys for one message: HKDF-SHA256 expanded from the conversation key with the message's nonce as its
    /// info, to 76 bytes, cut into the ChaCha20 key and nonce and the HMAC key.
    func messageKeys(nonce: Data) -> MessageKeys {
        let keys = HKDF<SHA256>.expand(pseudoRandomKey: bytes, info: nonce, outputByteCount: 76)
            .withUnsafeBytes { Data($0) }
        return MessageKeys(
            cipherKey: keys.subdata(in: 0..<32),
            cipherNonce: keys.subdata(in: 32..<44),
            macKey: keys.subdata(in: 44..<76)
        )
    }

    /// The keys one message is sealed with.
    struct MessageKeys {
        /// The ChaCha20 key, 32 bytes.
        let cipherKey: Data
        /// The ChaCha20 nonce, 12 bytes.
        let cipherNonce: Data
        /// The HMAC-SHA256 key, 32 bytes.
        let macKey: Data
    }

    /// The padded length of `length` bytes of text: at least 32, then in steps that grow with the length, an eighth
    /// of the next power of two beyond 256.
    static func paddedLength(_ length: Int) -> Int {
        guard length > 32 else { return 32 }
        let nextPower = 1 << (Int.bitWidth - (length - 1).leadingZeroBitCount)
        let chunk = nextPower <= 256 ? 32 : nextPower / 8
        return chunk * ((length - 1) / chunk + 1)
    }
}

extension ConversationKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A description that leaves the key out.
    public var description: String {
        "ConversationKey(redacted)"
    }

    /// The same as ``description``: it leaves the key out.
    public var debugDescription: String {
        description
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the key.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
