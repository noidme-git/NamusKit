import CryptoKit
import Foundation
import NamusSyntax

/// The words a string literal on its own in a text place lowers to (spec 8.7.3): its format string, and the key the
/// compiler derives from it, which the catalog's translations are found by.
package struct Words: Hashable, Sendable {
    /// The format string: the literal's text with each `%` written `%%`, and its `k`th interpolation written `%k$lld`
    /// for an integer and `%k$@` for any other value.
    package let format: String
    /// The key: the name of the declaration that holds the literal with its first letter made lower case, `.t`, and
    /// the first 12 lowercase hexadecimal digits of SHA-256 of the format string's UTF-8 bytes.
    package let key: String
    /// The kind of each placeholder of the format string, by position from 1.
    let kinds: [Placeholder.Kind]

    /// Words of `format`, whose key is `key` and whose placeholders have `kinds`.
    init(format: String, key: String, kinds: [Placeholder.Kind]) {
        self.format = format
        self.key = key
        self.kinds = kinds
    }

    /// The words of a literal whose value has `parts`, with `kinds` the kind of each interpolation in order, held by
    /// the declaration named `declaration`.
    init(_ parts: [StringLiteralValue.Part], kinds: [Placeholder.Kind], declaration: String) {
        var format = ""
        var position = 0
        for part in parts {
            switch part {
            case .text(let text):
                format += text.replacingOccurrences(of: "%", with: "%%")
            case .interpolation:
                let kind = position < kinds.count ? kinds[position] : .object
                position += 1
                format += "%\(position)$" + kind.rawValue
            }
        }
        let digest = SHA256.hash(data: Data(format.utf8)).map { byte in
            (byte < 16 ? "0" : "") + String(byte, radix: 16)
        }.joined()
        let prefix = declaration.prefix(1).lowercased() + declaration.dropFirst()
        self.init(format: format, key: prefix + ".t" + digest.prefix(12), kinds: kinds)
    }
}
