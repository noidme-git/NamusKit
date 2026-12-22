import Foundation

/// The rules every name in this kit follows, so a name someone gives themselves can't hide, reorder or flood the text
/// around it wherever an app shows it.
///
/// Names come from other people's invites and requests, so they're untrusted text. Cleaning keeps every script's
/// letters and emoji, and removes only what shows as nothing or changes how the text around it reads.
enum NameCleaning {
    /// The most characters a name keeps.
    static let maximumCharacterCount = 64

    /// The most bytes of UTF-8 a name keeps, so long emoji sequences can't make a name large.
    static let maximumByteCount = 256

    /// The most combining marks kept on one letter: enough for any script's vowel signs and accents, not a stack that
    /// spills over the lines around it.
    static let maximumMarksPerCharacter = 4

    /// The longest name an invite or message may carry, in bytes, before it's cleaned: four times what's kept, so a
    /// newer version can allow longer names without older ones refusing its invites.
    static let maximumReceivedByteCount = 1_024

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

    /// The black flag that starts an emoji tag sequence, such as the flags of England, Scotland and Wales.
    private static let tagSequenceBase: UInt32 = 0x1F3F4

    /// The tag characters, format characters an emoji tag sequence spells its region with.
    private static let tags: ClosedRange<UInt32> = 0xE0020...0xE007F

    /// The cancel tag, which ends an emoji tag sequence.
    private static let cancelTag: UInt32 = 0xE007F

    /// `name` made safe to show, or nil when nothing is left.
    ///
    /// Any run of whitespace, line breaks included, becomes one space, and none is left at either end; control
    /// characters, format characters other than the two joiners and an emoji tag sequence's tags, and the characters
    /// in ``hiddenScalars`` go; a letter keeps at most ``maximumMarksPerCharacter`` combining marks. A combining mark,
    /// variation selectors included, or a joiner with no letter or symbol before it in its word goes too, as it has
    /// nothing to show on or join, so a name made only of them is no name. Only then is the name put in canonical
    /// composed form (NFC), so characters a hidden one kept apart compose; and last it's cut to
    /// ``maximumCharacterCount`` characters and ``maximumByteCount`` bytes, never inside a character.
    static func clean(_ name: String?) -> String? {
        guard let name else { return nil }
        let cleaned = cut(String(visibleScalars(of: name)).precomposedStringWithCanonicalMapping)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// The scalars of `name` worth showing, with each run of whitespace as one space between words.
    private static func visibleScalars(of name: String) -> String.UnicodeScalarView {
        var kept = String.UnicodeScalarView()
        var marks = 0
        // Whether the word so far has a letter or symbol that marks can show on and joiners can join.
        var hasBase = false
        var spacePending = false
        var inTagSequence = false
        for scalar in name.unicodeScalars {
            let isTag = tags.contains(scalar.value)
            // Tags count only straight after the black flag or another tag of its sequence, up to the cancel tag.
            defer {
                inTagSequence = scalar.value == tagSequenceBase || (inTagSequence && isTag && scalar.value != cancelTag)
            }
            if scalar.properties.isWhitespace {
                spacePending = !kept.isEmpty
                marks = 0
                hasBase = false
                continue
            }
            if isTag ? !inTagSequence : isHidden(scalar) { continue }
            if isCombiningMark(scalar) {
                marks += 1
                if !hasBase || marks > maximumMarksPerCharacter { continue }
            } else if joiners.contains(scalar.value) {
                if !hasBase { continue }
            } else {
                marks = 0
                hasBase = true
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
