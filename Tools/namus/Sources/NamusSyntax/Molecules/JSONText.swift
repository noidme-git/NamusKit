/// Writes text as a JSON string the way RFC 8785 does (spec 11.3): only `"`, `\` and the controls U+0000 to U+001F
/// are escaped, in their shortest form, and every other character is written as itself.
enum JSONText {
    /// `text` as a JSON string, quotes included.
    static func string(_ text: String) -> String {
        var written = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22: written += "\\\""
            case 0x5C: written += "\\\\"
            case 0x08: written += "\\b"
            case 0x09: written += "\\t"
            case 0x0A: written += "\\n"
            case 0x0C: written += "\\f"
            case 0x0D: written += "\\r"
            case 0x00...0x1F:
                let digits = String(scalar.value, radix: 16)
                written += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
            default:
                written.unicodeScalars.append(scalar)
            }
        }
        return written + "\""
    }
}
