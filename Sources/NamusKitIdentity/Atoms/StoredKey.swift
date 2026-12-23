import Foundation

/// A private key that a ``KeyRing`` keeps: how it's made, and the bytes it's kept as.
///
/// A ring writes each key as its ``storedFormat`` byte followed by its ``storedBytes``, and reads it back with
/// ``init(storedBytes:)`` only when the first byte is that format. Conform a key type of your own to keep it in a ring
/// of its own:
///
/// ```swift
/// extension DeviceKey: StoredKey {
///     public static let storedFormat: UInt8 = 1
///     public static func generate() -> DeviceKey { DeviceKey() }
///     public init(storedBytes: Data) throws(IdentityError) { ... }
///     public var storedBytes: Data { rawRepresentation }
/// }
/// let deviceKeys = KeyRing<DeviceKey>(secrets: keychain, namespace: "device-keys")
/// ```
///
/// The stored bytes are secret. Keep the stored form once keys are kept in it: a key stored in one form must open in
/// every later version of the type.
public protocol StoredKey: Sendable {
    /// The version of the stored form, the byte a ring writes before ``storedBytes``. A ring refuses a stored key that
    /// starts with another byte, with ``IdentityError/unsupportedVersion``.
    static var storedFormat: UInt8 { get }

    /// Makes a new random key.
    ///
    /// - Throws: An error of the key type's own if no key could be made.
    static func generate() throws -> Self

    /// Opens a key from the bytes ``storedBytes`` gave, without the format byte.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if the bytes don't hold a key of this type.
    init(storedBytes: Data) throws(IdentityError)

    /// The key as it's kept, without the format byte. It's secret: keep it only in a secret store.
    var storedBytes: Data { get }
}

extension Identity: StoredKey {
    /// Format 1: the signing key's 32-byte seed, then the private agreement key's 32 bytes.
    public static var storedFormat: UInt8 {
        1
    }

    /// Makes a new identity with random keys, as ``init()`` does.
    public static func generate() -> Identity {
        Identity()
    }

    /// Opens an identity from its 64 stored bytes: the signing key's seed, then the private agreement key.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if there aren't 64 bytes.
    public init(storedBytes: Data) throws(IdentityError) {
        let bytes = [UInt8](storedBytes)
        guard bytes.count == 64,
              let signingKey = try? SigningKey(rawRepresentation: bytes[0 ..< 32]),
              let agreementKey = try? PrivateAgreementKey(rawRepresentation: bytes[32 ..< 64]) else {
            throw .malformedStoredData
        }
        self.init(signingKey: signingKey, agreementKey: agreementKey)
    }

    /// The signing key's seed, then the private agreement key: 64 secret bytes.
    public var storedBytes: Data {
        signingKey.rawRepresentation + agreementKey.rawRepresentation
    }
}

extension SigningKey: StoredKey {
    /// Format 1: the key's 32-byte seed.
    public static var storedFormat: UInt8 {
        1
    }

    /// Makes a new random signing key, as ``init()`` does.
    public static func generate() -> SigningKey {
        SigningKey()
    }

    /// Opens a signing key from its 32-byte seed.
    ///
    /// - Throws: ``IdentityError/malformedStoredData`` if there aren't 32 bytes.
    public init(storedBytes: Data) throws(IdentityError) {
        do {
            try self.init(rawRepresentation: storedBytes)
        } catch {
            throw .malformedStoredData
        }
    }

    /// The key's 32-byte seed, the same as ``rawRepresentation``.
    public var storedBytes: Data {
        rawRepresentation
    }
}
