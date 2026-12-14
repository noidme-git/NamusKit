import NamusKitLanguage

/// The forms that 8.12 gives values written in the source, each a test of a string. A **letter** is an ASCII
/// letter, a **small letter** `a` to `z`, a **capital** `A` to `Z` and a **digit** `0` to `9`.
enum Forms {
    /// Whether `text` is an identifier of 0.1 §2: lower camel case ASCII, 1 to 48 characters.
    static func isIdentifier(_ text: String) -> Bool {
        Identifier(rawValue: text) != nil
    }

    /// Whether `text` is URL text: one or more letters, digits, `.`, `_`, `~` and `-`, not only `.`.
    static func isURLText(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        return !scalars.isEmpty && scalars.contains { $0 != "." }
            && scalars.allSatisfy { isLetterOrDigit($0) || ".~_-".unicodeScalars.contains($0) }
    }

    /// Whether `text` names a bundled content file (8.8.5): a small letter, then at most 47 letters, digits and
    /// `-`.
    static func isBundledName(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, ("a"..."z").contains(first), scalars.count <= 48 else { return false }
        return scalars.allSatisfy { isLetterOrDigit($0) || $0 == "-" }
    }

    /// Whether `scalar` is an ASCII letter or digit.
    static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }
}
