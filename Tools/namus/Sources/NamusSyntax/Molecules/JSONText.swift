/// Writes text as a JSON string, quotes included.
enum JSONText {
    /// `text` as a JSON string that shows as written wherever it is printed: as ``canonicalString(_:)`` writes it,
    /// and each other character a terminal or an editor acts on instead of drawing (DEL, the C1 controls, the bidi
    /// characters and the separators of 4.2) is an escape too, such as `\u202e`, which decodes to the same text.
    /// Diagnostics write every string they hold this way, since a path or a quote from a file may hold any character.
    static func string(_ text: String) -> String {
        written(text, escaping: CharacterClasses.isForbidden)
    }

    /// `text` as a JSON string the way RFC 8785 writes it (spec 11.3): only `"`, `\` and the controls U+0000 to
    /// U+001F are escaped, in their shortest form, and every other character is written as itself. For a listing
    /// that must equal the conformance vectors byte for byte.
    static func canonicalString(_ text: String) -> String {
        written(text) { _ in false }
    }

    /// `text` as a JSON string, with `"`, `\`, the controls U+0000 to U+001F and each character `isEscaped` accepts
    /// written as escapes.
    private static func written(_ text: String, escaping isEscaped: (UInt32) -> Bool) -> String {
        var written = "\""
        for scalar in text.unicodeScalars {
            if let short = shortEscapes[scalar.value] {
                written += short
            } else if scalar.value < 0x20 || isEscaped(scalar.value) {
                for unit in String(scalar).utf16 { written += escape(unit) }
            } else {
                written.unicodeScalars.append(scalar)
            }
        }
        return written + "\""
    }

    /// The escapes JSON writes in two characters, by the character they stand for.
    private static let shortEscapes: [UInt32: String] = [
        0x22: "\\\"", 0x5C: "\\\\", 0x08: "\\b", 0x09: "\\t", 0x0A: "\\n", 0x0C: "\\f", 0x0D: "\\r"
    ]

    /// `\u` and the four lowercase hexadecimal digits of a UTF-16 code unit.
    private static func escape(_ unit: UInt16) -> String {
        let digits = String(unit, radix: 16)
        return "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
    }
}
