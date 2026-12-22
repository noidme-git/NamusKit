import Foundation

/// The rules a group's name follows, so a name someone gives a group can't hide, reorder or flood the text around it
/// wherever an app shows it.
///
/// Names come from other people's records, so they're untrusted text. Cleaning keeps every script's letters and emoji,
/// and removes only what shows as nothing or changes how the text around it reads. It reads the system's Unicode
/// data (composition, character kinds, emoji, where one character ends), so devices whose systems share a Unicode
/// version clean a name the same way. A character newer than a device's Unicode data can be kept, dropped or counted
/// differently there, so members may see such a name differently. A record's signature covers the name as its author
/// sent it, never as a device cleaned it, so this changes only what's shown.
enum GroupName {
    /// The most characters a name keeps.
    static let maximumCharacterCount = GroupState.maximumNameLength

    /// The most bytes of UTF-8 a name keeps, so long emoji sequences can't make a name large.
    static let maximumByteCount = 4 * maximumCharacterCount

    /// The most combining marks kept on one letter: enough for any script's vowel signs and accents, not a stack that
    /// spills over the lines around it.
    static let maximumMarksPerCharacter = 4

    /// Characters that reorder or hide the text around them, or show as nothing, beyond the format and control
    /// characters that go anyway.
    private static let hiddenScalars: Set<UInt32> = [
        0x061C,                                 // Arabic letter mark
        0x200B, 0x200E, 0x200F,                 // zero-width space; left-to-right and right-to-left marks
        0x202A, 0x202B, 0x202C, 0x202D, 0x202E, // directional embeddings, pop and overrides
        0x2060,                                 // word joiner
        0x2066, 0x2067, 0x2068, 0x2069,         // directional isolates
        0xFEFF,                                 // zero-width no-break space
        0x034F,                                 // combining grapheme joiner
        0x115F, 0x1160, 0x3164, 0xFFA0,         // Hangul fillers, which are letters that show as nothing
        0x2800                                  // braille blank
    ]

    /// Format characters scripts need: the zero-width non-joiner and joiner, which Indic scripts use for their
    /// conjuncts and emoji sequences join with.
    private static let joiners: Set<UInt32> = [0x200C, 0x200D]

    /// `name` made safe to show; empty when nothing is left.
    ///
    /// The name is put in canonical composed form (NFC); any run of whitespace, line breaks included, becomes one
    /// space, and none is left at either end; control characters, format characters other than the two joiners and
    /// the tags of an emoji tag sequence, and the characters in ``hiddenScalars`` go; a letter keeps at most
    /// ``maximumMarksPerCharacter`` combining marks; and the name is cut to ``maximumCharacterCount`` characters and
    /// ``maximumByteCount`` bytes, never inside a character.
    static func clean(_ name: String) -> String {
        cut(String(visibleScalars(of: name.precomposedStringWithCanonicalMapping)))
    }

    /// The scalars of `name` worth showing, with each run of whitespace as one space between words.
    private static func visibleScalars(of name: String) -> String.UnicodeScalarView {
        var kept = String.UnicodeScalarView()
        var marks = 0
        var spacePending = false
        for scalar in name.unicodeScalars {
            if scalar.properties.isWhitespace {
                spacePending = !kept.isEmpty
                marks = 0
                continue
            }
            if isTag(scalar) {
                // Tags spell out an emoji tag sequence, such as a subdivision's flag, after an emoji.
                if !spacePending, let last = kept.last, last.properties.isEmoji || isTag(last) {
                    kept.append(scalar)
                }
                continue
            }
            if isHidden(scalar) { continue }
            if isCombiningMark(scalar) {
                marks += 1
                if marks > maximumMarksPerCharacter { continue }
            } else {
                marks = 0
            }
            if spacePending {
                kept.append(" ")
                spacePending = false
            }
            kept.append(scalar)
        }
        return kept
    }

    /// `name` cut to the most characters and bytes a name keeps, without a space at its end.
    private static func cut(_ name: String) -> String {
        var name = name
        if name.count > maximumCharacterCount {
            name = String(name.prefix(maximumCharacterCount))
        }
        while name.utf8.count > maximumByteCount {
            name.removeLast()
        }
        while name.last == " " {
            name.removeLast()
        }
        return name
    }

    /// Whether `scalar` is a combining mark, which shows on the character before it.
    private static func isCombiningMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// Whether `scalar` is a tag character, U+E0020 to U+E007F: invisible on its own, it spells out an emoji tag
    /// sequence after an emoji.
    private static func isTag(_ scalar: Unicode.Scalar) -> Bool {
        (0xE0020 ... 0xE007F).contains(scalar.value)
    }

    /// Whether `scalar` goes from a name. Whitespace is handled before this: it becomes a space.
    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if hiddenScalars.contains(scalar.value) { return true }
        switch scalar.properties.generalCategory {
        case .control: return true
        case .format: return joiners.contains(scalar.value) == false
        default: return false
        }
    }
}
