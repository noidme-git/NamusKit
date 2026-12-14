/// The characters chapter 4 refuses or treats apart, as the lists of 4.2 and 4.3 give them, with no Unicode data
/// files: those lists are normative and fixed to Unicode 16.0.0.
///
/// A tool shows a line of text it didn't write, such as a path, with ``shownOnOneLine(_:)``.
public enum CharacterClasses {
    /// Whether the code point is refused everywhere in a source file (4.2): the C0 controls but tab, line feed and
    /// carriage return; DEL and the C1 controls; the bidi marks, embeddings, overrides and isolates; the line and
    /// paragraph separators; the byte order mark; and the interlinear annotation characters.
    static func isForbidden(_ value: UInt32) -> Bool {
        switch value {
        case 0x0000...0x0008, 0x000B, 0x000C, 0x000E...0x001F, 0x007F...0x009F: true
        case 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: true
        case 0x2028, 0x2029, 0xFEFF, 0xFFF9...0xFFFB: true
        default: false
        }
    }

    /// Whether the code point is default-ignorable: it draws nothing (4.3, Unicode 16.0.0).
    static func isDefaultIgnorable(_ value: UInt32) -> Bool {
        switch value {
        case 0x00AD, 0x034F, 0x061C, 0x115F...0x1160, 0x17B4...0x17B5, 0x180B...0x180F, 0x200B...0x200F,
             0x202A...0x202E, 0x2060...0x206F, 0x3164, 0xFE00...0xFE0F, 0xFEFF, 0xFFA0, 0xFFF0...0xFFF8,
             0x1BCA0...0x1BCA3, 0x1D173...0x1D17A, 0xE0000...0xE0FFF:
            true
        default: false
        }
    }

    /// Whether a default-ignorable code point may stand raw in a string literal, because writing needs it there
    /// (4.3): the zero-width non-joiner and joiner, the variation selectors and the tag characters.
    static func isAllowedRawInString(_ value: UInt32) -> Bool {
        switch value {
        case 0x200C, 0x200D, 0xFE00...0xFE0F, 0xE0100...0xE01EF, 0xE0020...0xE007F: true
        default: false
        }
    }

    /// The code point as the spec writes it, `U+` and at least four uppercase hexadecimal digits: `U+202E`.
    static func written(_ value: UInt32) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }

    /// `text` as one line that a terminal shows as written: each character a terminal acts on instead of drawing
    /// (every C0 control, tab, line feed and carriage return among them, and the characters of 4.2: DEL, the C1
    /// controls, the bidi characters and the separators) is written as its code point, as ``written(_:)`` writes it;
    /// every other character is itself.
    public static func shownOnOneLine(_ text: String) -> String {
        var shown = ""
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || isForbidden(scalar.value) {
                shown += written(scalar.value)
            } else {
                shown.unicodeScalars.append(scalar)
            }
        }
        return shown
    }
}
