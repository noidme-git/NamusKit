/// The clean-text rule of the 0.1 format (its section 2), which every string of a definition file meets: no C0
/// control, tab, line feed and carriage return included; no DEL or C1 control; and no bidi mark, embedding,
/// override or isolate. The rule's owner is the 0.1 format's kit, which refuses a file that breaks it (N0105).
/// The checker holds to it the strings that reach the IR as they are written: every string but words (11.7).
enum CleanText {
    /// Whether `text` meets the rule.
    static func isMet(by text: String) -> Bool {
        !text.unicodeScalars.contains { isRefused($0.value) }
    }

    /// Whether the rule refuses the code point.
    static func isRefused(_ value: UInt32) -> Bool {
        switch value {
        case 0x0000...0x001F, 0x007F...0x009F: true
        case 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }
}
