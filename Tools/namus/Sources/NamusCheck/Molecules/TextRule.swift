import NamusKitLanguage
import NamusSyntax

/// The text rule of 4.11.6: a string literal's value meets the content string rule of the 0.1 format, whose owner
/// is that format's kit. Each text segment is held to it on its own, as if it were a whole string, and the length
/// is counted over the whole value, each interpolation counting as one character.
enum TextRule {
    /// Whether `value` meets the rule.
    static func isMet(by value: StringLiteralValue) -> Bool {
        var length = 0
        for part in value.parts {
            switch part {
            case .text(let text):
                guard ContentRules.isValidString(text) else { return false }
                length += text.unicodeScalars.count
            case .interpolation:
                length += 1
            }
        }
        return length <= Limits.standard.contentStringLength
    }
}
