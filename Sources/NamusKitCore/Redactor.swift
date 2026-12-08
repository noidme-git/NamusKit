import CryptoKit
import Foundation

/// Turns identifiers into short salted hashes, so a log can follow one identifier from line to line without
/// revealing it.
///
/// Under one salt, the same identifier always gets the same token, such as `<id:3fa9c1>`. A token can't be turned
/// back into its identifier, and can't be matched with a token made under another salt, so logs from two installs
/// can't be joined up. Keep one salt per install and never send it anywhere: ``init(keepingSaltIn:key:)`` makes one
/// and keeps it for you. Removing the salt makes every identifier's token new.
///
/// A token is six hex digits: short enough to read, and two identifiers in one log rarely share one.
///
/// ```swift
/// let redactor = Redactor(keepingSaltIn: settings, key: "log.salt")
/// redactor.redact(accountID) // "<id:3fa9c1>"
/// ```
///
/// A ``Log`` applies its redactor to every value interpolated with `redacted:`.
public struct Redactor: Sendable {
    /// The written form of an identifier redacted without a salt: it shows that something was there, and nothing more.
    static let hiddenToken = "<redacted>"
    /// The size of a salt this type makes.
    static let saltByteCount = 32
    /// A kept salt shorter than this is replaced, as too weak to hide identifiers.
    static let minimumSaltByteCount = 16

    private let key: SymmetricKey

    /// Creates a redactor that hashes with `salt`.
    ///
    /// Use at least 32 random bytes, kept for the life of the install and never shared.
    public init(salt: Data) {
        key = SymmetricKey(data: salt)
    }

    /// Creates a redactor with a new random salt, so tokens match only within this redactor's lifetime.
    public init() {
        self.init(salt: Self.makeSalt())
    }

    /// Creates a redactor with the salt kept in `store` under `key`, making and saving a random one the first time.
    ///
    /// A kept salt shorter than 16 bytes is replaced with a new one.
    public init(keepingSaltIn store: any KeyValueStore, key: String) {
        if let salt = store.data(for: key), salt.count >= Self.minimumSaltByteCount {
            self.init(salt: salt)
        } else {
            let salt = Self.makeSalt()
            store.set(salt, for: key)
            self.init(salt: salt)
        }
    }

    /// The token for an identifier, hashed from its description.
    ///
    /// Canonically equivalent strings get the same token, as they're equal in Swift: "é" written as one character
    /// and "e" followed by a combining accent hash alike. Case matters: lowercase case-insensitive identifiers first.
    public func redact(_ identifier: some CustomStringConvertible) -> String {
        redact(Self.bytes(of: identifier.description))
    }

    /// The token for an identifier's bytes, such as a raw key or a hash.
    public func redact(_ identifier: Data) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: identifier, using: key)
        let hexDigits = Array("0123456789abcdef")
        var token = "<id:"
        for byte in code.prefix(3) {
            token.append(hexDigits[Int(byte >> 4)])
            token.append(hexDigits[Int(byte & 0x0F)])
        }
        token.append(">")
        return token
    }

    /// The bytes an identifier's text is hashed from: its UTF-8 in canonical composed form.
    static func bytes(of text: String) -> Data {
        Data(text.precomposedStringWithCanonicalMapping.utf8)
    }

    private static func makeSalt() -> Data {
        SymmetricKey(size: SymmetricKeySize(bitCount: saltByteCount * 8)).withUnsafeBytes { Data($0) }
    }
}
