import Foundation

/// A name made ready to compare with others for how it looks, not how it's spelled: to spot someone new who took a
/// contact's name.
///
/// Two names look alike when they're the same; when they're the same once case, width and accents are set aside,
/// letters from other scripts that look like Latin ones count as those ("Аda" with a Cyrillic "А"), and "I", "1" and
/// "|" count as "l", "0" as "o", "rn" as "m" and "vv" as "w"; or when only their letters and digits are the same
/// ("A.da", "A da"). A name with no letter or digit, such as one only of emoji, looks like nobody's.
///
/// The names come from NamusKitContacts, which already took out what hides or reorders text, so only how letters look
/// is left to fold here.
struct LookalikeName: Sendable, Hashable {
    /// How alike two names look, closest first.
    enum Closeness: Int, Sendable, Comparable {
        /// The same name.
        case same
        /// The same once case, width, accents and look-alike letters are set aside.
        case sameSkeleton
        /// The same letters and digits, once spaces, dots and symbols are set aside too.
        case sameLetters

        static func < (lhs: Closeness, rhs: Closeness) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The name as it is.
    let name: String
    /// The name with case, width, accents and look-alike letters folded away; empty for a name with nothing to fold.
    let skeleton: String
    /// The skeleton of only the name's letters, marks and digits, made from the name as typed and in lower case:
    /// the skeleton maps a capital "I" to "l", so "RAVI" and "Ravi" meet only in lower case. Empty for a name with no
    /// letter or digit.
    let letters: Set<String>

    /// Prepares `name` for comparing.
    init(_ name: String) {
        self.name = name
        skeleton = Self.skeleton(of: name)
        letters = Set([name, name.lowercased()].map(Self.lettersSkeleton(of:)).filter { !$0.isEmpty })
    }

    /// How alike this name and `other` look; nil when they don't.
    func closeness(to other: LookalikeName) -> Closeness? {
        guard !letters.isEmpty, !other.letters.isEmpty else { return nil }
        if name == other.name { return .same }
        if skeleton == other.skeleton { return .sameSkeleton }
        if !letters.isDisjoint(with: other.letters) { return .sameLetters }
        return nil
    }

    /// `name` with look-alike letters mapped to Latin ones, and case, width and accents folded away, its words
    /// joined by single spaces.
    static func skeleton(of name: String) -> String {
        var mapped = String.UnicodeScalarView()
        for scalar in name.precomposedStringWithCompatibilityMapping.unicodeScalars {
            if isJoinerOrSelector(scalar) { continue }
            mapped.append(lookalikes[scalar] ?? scalar)
        }
        let folded = String(mapped)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacing("rn", with: "m")
            .replacing("vv", with: "w")
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The skeleton of `name`'s letters, marks and digits alone, folded again so letters that met when a space or a
    /// dot went map as they would in one word.
    private static func lettersSkeleton(of name: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in skeleton(of: name).unicodeScalars where isLetterMarkOrDigit(scalar) {
            kept.append(scalar)
        }
        return skeleton(of: String(kept))
    }

    private static func isLetterMarkOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .otherLetter, .modifierLetter,
             .nonspacingMark, .spacingMark, .decimalNumber, .letterNumber, .otherNumber:
            true
        default:
            false
        }
    }

    /// Joiners, variation selectors and tags, which change how a name's emoji or letters join, not which they are.
    private static func isJoinerOrSelector(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x034F, 0x180B...0x180D, 0x180F, 0x200C, 0x200D, 0xFE00...0xFE0F, 0xE0000...0xE007F, 0xE0100...0xE01EF:
            true
        default:
            false
        }
    }

    /// Letters that look like Latin ones, mapped before case is folded, so a capital keeps its own look-alike: a
    /// Cyrillic "Н" looks like "H", not "n".
    private static let lookalikes: [Unicode.Scalar: Unicode.Scalar] = [
        // Cyrillic
        "\u{0410}": "A", "\u{0430}": "a", "\u{0412}": "B", "\u{0415}": "E", "\u{0435}": "e",
        "\u{0401}": "E", "\u{0451}": "e", "\u{041A}": "K", "\u{041C}": "M", "\u{041D}": "H",
        "\u{041E}": "O", "\u{043E}": "o", "\u{0420}": "P", "\u{0440}": "p", "\u{0421}": "C",
        "\u{0441}": "c", "\u{0422}": "T", "\u{0423}": "Y", "\u{0443}": "y", "\u{0425}": "X",
        "\u{0445}": "x", "\u{0405}": "S", "\u{0455}": "s", "\u{0406}": "l", "\u{0456}": "i",
        "\u{0408}": "J", "\u{0458}": "j", "\u{04C0}": "l", "\u{04CF}": "l", "\u{0501}": "d",
        "\u{051B}": "q", "\u{051D}": "w", "\u{04BB}": "h", "\u{04AF}": "y",
        // Greek
        "\u{0391}": "A", "\u{03B1}": "a", "\u{0392}": "B", "\u{0395}": "E", "\u{03B5}": "e",
        "\u{0396}": "Z", "\u{0397}": "H", "\u{0399}": "l", "\u{03B9}": "i", "\u{039A}": "K",
        "\u{03BA}": "k", "\u{039C}": "M", "\u{039D}": "N", "\u{03BD}": "v", "\u{039F}": "O",
        "\u{03BF}": "o", "\u{03A1}": "P", "\u{03C1}": "p", "\u{03A4}": "T", "\u{03A5}": "Y",
        "\u{03C5}": "u", "\u{03A7}": "X", "\u{03C7}": "x", "\u{03C9}": "w",
        // Latin and digits
        "I": "l", "1": "l", "|": "l", "0": "o", "\u{0261}": "g"
    ]
}
