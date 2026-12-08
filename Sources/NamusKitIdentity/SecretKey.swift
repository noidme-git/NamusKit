import CryptoKit
import Foundation

/// A 256-bit secret key that seals and opens data with ChaCha20-Poly1305 and derives further keys with HKDF-SHA256.
///
/// Make one at random, agree one with ``PrivateAgreementKey/sharedKey(with:info:salt:)``, or derive one from another
/// with ``derivedKey(info:salt:)``. Its description never shows the key.
///
/// ```swift
/// let key = SecretKey()
/// let sealed = try key.seal(message, authenticating: header)
/// let opened = try key.open(sealed, authenticating: header)
/// ```
///
/// Sealed data is one format-version byte (1), then the 12-byte random nonce, the ciphertext and the 16-byte tag,
/// as RFC 8439 defines them. Each seal picks a new random nonce, so use one key for at most about four billion seals.
public struct SecretKey: Sendable {
    static let byteCount = 32

    let key: SymmetricKey

    init(_ key: SymmetricKey) {
        self.key = key
    }

    /// Creates a new random secret key.
    public init() {
        key = SymmetricKey(size: .bits256)
    }

    /// Creates a secret key from its 32 raw bytes, the form ``rawRepresentation`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let count = rawRepresentation.withUnsafeBytes { $0.count }
        guard count == Self.byteCount else { throw IdentityError.invalidKey }
        key = SymmetricKey(data: rawRepresentation)
    }

    /// The key's 32 raw bytes. They're secret: keep them only in a secret store.
    public var rawRepresentation: Data {
        key.withUnsafeBytes { Data($0) }
    }

    /// A new key derived from this one with HKDF-SHA256.
    ///
    /// The same key, `info` and `salt` always give the same result, and different ones give unrelated keys. Use one
    /// `info` per purpose, such as `Data("messages".utf8)`, to keep a key from serving two.
    ///
    /// - Parameters:
    ///   - info: What the new key is for.
    ///   - salt: An optional HKDF salt; empty by default.
    public func derivedKey(info: some DataProtocol, salt: some DataProtocol = Data()) -> SecretKey {
        SecretKey(HKDF<SHA256>.deriveKey(
            inputKeyMaterial: key,
            salt: salt,
            info: info,
            outputByteCount: Self.byteCount
        ))
    }

    /// Seals `message` so only holders of this key can open it and nobody can change it unnoticed.
    ///
    /// - Parameters:
    ///   - message: The data to seal.
    ///   - associatedData: Data the sealed message is bound to but doesn't carry, such as a header sent alongside;
    ///     opening needs the same bytes. Empty by default.
    /// - Returns: The sealed data, 29 bytes longer than `message`.
    /// - Throws: ``IdentityError/sealingFailed`` if CryptoKit can't seal, which isn't expected.
    public func seal(
        _ message: some DataProtocol,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> Data {
        do {
            let box = try ChaChaPoly.seal(message, using: key, authenticating: associatedData)
            var sealed = Data([SealedBoxFormat.version])
            sealed.append(box.combined)
            return sealed
        } catch {
            throw IdentityError.sealingFailed
        }
    }

    /// Opens data ``seal(_:authenticating:)`` sealed with this key.
    ///
    /// - Parameters:
    ///   - sealedData: The sealed data.
    ///   - associatedData: The same associated data it was sealed with. Empty by default.
    /// - Returns: The original message.
    /// - Throws: ``IdentityError/unsupportedVersion`` if the data starts with a format version this kit doesn't read,
    ///   ``IdentityError/malformedSealedData`` if it's too short, and ``IdentityError/authenticationFailed`` if it was
    ///   changed, sealed with another key, or bound to other associated data.
    public func open(
        _ sealedData: some DataProtocol,
        authenticating associatedData: some DataProtocol = Data()
    ) throws(IdentityError) -> Data {
        let sealed = Data(sealedData)
        guard let version = sealed.first else { throw .malformedSealedData }
        guard version == SealedBoxFormat.version else { throw .unsupportedVersion }
        guard sealed.count >= SealedBoxFormat.minimumByteCount else { throw .malformedSealedData }
        do {
            let box = try ChaChaPoly.SealedBox(combined: Data(sealed.dropFirst()))
            return try ChaChaPoly.open(box, using: key, authenticating: associatedData)
        } catch {
            throw IdentityError.authenticationFailed
        }
    }
}

/// The layout of data a ``SecretKey`` seals: version, nonce, ciphertext, tag.
enum SealedBoxFormat {
    static let version: UInt8 = 1
    static let nonceByteCount = 12
    static let tagByteCount = 16
    static let minimumByteCount = 1 + nonceByteCount + tagByteCount
}

extension SecretKey: CustomStringConvertible, CustomReflectable {
    /// A description that leaves the key out.
    public var description: String {
        "SecretKey(redacted)"
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the key.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
