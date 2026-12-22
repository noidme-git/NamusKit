import CryptoKit
import Foundation

/// Turns identifiers into short salted hashes, so a log can follow one identifier from line to line without
/// revealing it.
///
/// Under one salt, the same identifier always gets the same token, such as `<id:3fa9c1>`. A token can't be turned
/// back into its identifier, and can't be matched with a token made under another salt, so logs from two installs
/// can't be joined up. Whoever has the salt, though, can hash guesses at a phone number or an email address until one
/// matches, so keep one salt per install with the app's secrets, and never send it anywhere:
/// ``init(keepingSaltIn:key:log:)`` makes one and keeps it for you. An app and its extensions get matching tokens only
/// from a salt kept in a store they share. Removing the salt makes every identifier's token new.
///
/// A token is six hex digits, 24 bits: short enough to read, but not unique. In a log with a thousand different
/// identifiers, two of them share a token about one time in thirty, and past about five thousand it's more likely than
/// not. So two lines with one token are probably about one identifier, not certainly.
///
/// ```swift
/// let redactor = Redactor(keepingSaltIn: secrets, key: "log.salt")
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
    /// Use 32 random bytes, kept for the life of the install and never shared.
    ///
    /// - Precondition: `salt` has at least 16 bytes.
    public init(salt: Data) {
        precondition(salt.count >= Self.minimumSaltByteCount, "A salt has at least 16 bytes.")
        key = SymmetricKey(data: salt)
    }

    /// Creates a redactor with a new random salt, so tokens match only within this redactor's lifetime.
    public init() {
        self.init(salt: Self.makeSalt())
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

    /// A new random salt of ``saltByteCount`` bytes.
    static func makeSalt() -> Data {
        SymmetricKey(size: SymmetricKeySize(bitCount: saltByteCount * 8)).withUnsafeBytes { Data($0) }
    }
}
