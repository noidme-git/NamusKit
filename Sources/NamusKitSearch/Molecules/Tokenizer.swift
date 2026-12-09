import Foundation

/// A word or an emoji in a text: where it is, and the key the index matches it by.
struct Token: Equatable, Sendable {
    /// Where the token is in the text it was read from.
    var range: Range<String.Index>

    /// The token folded to the one form the index holds and queries look for. Never empty, and never holds a space or
    /// ASCII punctuation, so FTS5's `ascii` tokenizer reads it as one token.
    var key: String
}

/// How the index reads text: as tokens, each folded to a key, so that a word matches however it was typed.
///
/// A word is a run of letters and digits, with the marks and joiners on them, so a word in an Indian script keeps its
/// vowel signs and viramas: "नमस्ते" is one word, not "नमस" and "त". Invisible formatting inside a word, such as a soft
/// hyphen or a word joiner, is part of it, so text pasted from a web page or a PDF reads as it shows. Punctuation,
/// spaces, zero-width spaces and the invisible operators of mathematics separate words. Emoji are tokens of their own,
/// so "party🎉" is found by "party" and by "🎉". Scripts written without spaces between words (Chinese, Japanese,
/// Thai, Lao, Khmer and Myanmar) are read a character at a time, so a query finds a run of characters anywhere in a
/// sentence.
///
/// A key ignores case, accents and width ("Café" is "cafe", "ＨＥＬＬＯ" is "hello", "Straße" is "strasse"), and what
/// keyboards type differently for one word:
///
/// - compatibility forms are plain letters ("ﬁ" is "fi"), and a vowel sign typed in two parts is the one sign (Tamil
///   "கொ", Telugu "కై");
/// - joiners, variation selectors and skin tones are left out ("👍🏽" is "👍", "❤️" is "❤");
/// - a nukta is left out ("ज़िंदगी" is "जिंदगी"), and in Devanagari a chandrabindu is an anusvara ("चाँद" is "चांद"),
///   as is a nasal with a virama before another consonant ("हिन्दी" is "हिंदी");
/// - digits in any script are 0–9 ("२०२४" is "2024").
///
/// The index stores keys and queries look for keys, so the two always agree. SQLite's own `unicode61` tokenizer can't
/// do this: it splits Indian-script words at their vowel signs, drops most emoji, and folds none of the forms above.
enum Tokenizer {
    /// The tokens of `text`, in order.
    static func tokens(in text: String) -> [Token] {
        var tokens: [Token] = []
        var wordStart: String.Index?
        var index = text.startIndex

        func add(_ range: Range<String.Index>) {
            let folded = key(for: text[range])
            if !folded.isEmpty {
                tokens.append(Token(range: range, key: folded))
            }
        }

        func endWord() {
            if let start = wordStart {
                add(start..<index)
                wordStart = nil
            }
        }

        for character in text {
            let next = text.utf8.index(index, offsetBy: character.utf8.count)
            switch role(of: character) {
            case .wordPart:
                if wordStart == nil {
                    wordStart = index
                }
            case .formatting:
                break
            case .standalone:
                endWord()
                add(index..<next)
            case .separator:
                endWord()
            }
            index = next
        }
        if let start = wordStart {
            add(start..<text.endIndex)
        }
        return tokens
    }

    /// The keys of `text`'s tokens, in order.
    static func keys(in text: String) -> [String] {
        tokens(in: text).map(\.key)
    }

    /// The key a word or an emoji is matched by; empty when nothing in it is.
    static func key(for token: Substring) -> String {
        // Most words are plain ASCII letters and digits, which only need lowercasing.
        if token.utf8.allSatisfy({ $0 < 0x80 }) {
            return token.lowercased()
        }
        let folded = String(token)
            .precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            // Folding can split a vowel sign in two again.
            .precomposedStringWithCompatibilityMapping
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(folded.unicodeScalars.count)
        for scalar in folded.unicodeScalars {
            if let kept = keyForm(of: scalar) {
                scalars.append(kept)
            }
        }
        return String(joiningNasals(in: scalars))
    }

    // MARK: - Reading characters

    /// What a character is to the tokenizer.
    private enum Role {
        /// Part of a word, which runs on through the parts of words after it.
        case wordPart
        /// Invisible formatting, such as a soft hyphen or a word joiner: part of a word it's inside, and nothing
        /// outside one.
        case formatting
        /// A token on its own: an emoji, or a character of a script written without spaces between words.
        case standalone
        /// Between tokens: spaces, punctuation, and symbols other than emoji.
        case separator
    }

    /// The invisible formatting characters that separate words: the zero-width space, and the invisible operators of
    /// mathematics (function application, times, separator and plus).
    private static let separatingFormats: Set<UInt32> = [0x200B, 0x2061, 0x2062, 0x2063, 0x2064]

    private static func role(of character: Character) -> Role {
        // A character can start with formatting written before what it formats, such as the Arabic number sign before
        // a digit: it's read as what follows.
        let scalars = character.unicodeScalars
        guard let first = scalars.first(where: { $0.properties.generalCategory != .format }) else {
            let isSeparating = scalars.contains { separatingFormats.contains($0.value) }
            return isSeparating ? .separator : .formatting
        }
        let properties = first.properties
        // Unicode counts digits, "#" and "*" as emoji too, as keycaps start with them; they're read as what they are.
        if !first.isASCII, properties.isEmoji {
            return .standalone
        }
        switch properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return isWrittenWithoutSpaces(first) ? .standalone : .wordPart
        case .decimalNumber, .letterNumber, .otherNumber, .privateUse:
            return .wordPart
        default:
            return .separator
        }
    }

    /// Whether a letter belongs to a script written without spaces between words.
    private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0EFF, // Thai and Lao
             0x1000...0x109F, // Myanmar
             0x1780...0x17FF, // Khmer
             0x3005...0x3007, // 々, 〆 and 〇
             0x3040...0x30FF, // Hiragana and Katakana
             0x31F0...0x31FF, // Katakana's small letters for Ainu
             0x3400...0x4DBF, // CJK ideographs, extension A
             0x4E00...0x9FFF, // CJK ideographs
             0xF900...0xFAFF, // CJK compatibility ideographs
             0xFF66...0xFF9F, // halfwidth Katakana
             0x20000...0x3FFFF: // CJK ideographs, extensions B and on
            return true
        default:
            return false
        }
    }

    // MARK: - Folding

    private static let nuktas: Set<UInt32> = [0x093C, 0x09BC, 0x0A3C, 0x0ABC, 0x0B3C, 0x0C3C, 0x0CBC]
    private static let skinTones: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF
    private static let chandrabindu: UInt32 = 0x0901
    private static let anusvara: Unicode.Scalar = "\u{0902}"
    private static let virama: Unicode.Scalar = "\u{094D}"
    /// ङ ञ ण न म
    private static let devanagariNasals: Set<UInt32> = [0x0919, 0x091E, 0x0923, 0x0928, 0x092E]
    /// क to ह
    private static let devanagariConsonants: ClosedRange<UInt32> = 0x0915...0x0939

    /// What a scalar of a folded token is in its key, or nil when the key leaves it out.
    private static func keyForm(of scalar: Unicode.Scalar) -> Unicode.Scalar? {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .format, .control, .enclosingMark, .spaceSeparator, .lineSeparator, .paragraphSeparator:
            // Joiners, direction marks and keycaps, and spaces a compatibility form can bring.
            return nil
        default:
            break
        }
        if properties.isVariationSelector || skinTones.contains(scalar.value) || nuktas.contains(scalar.value) {
            return nil
        }
        if scalar.isASCII {
            // A compatibility form can bring back uppercase letters, or punctuation, which would split the key in FTS5.
            switch scalar.value {
            case 0x30...0x39, 0x61...0x7A: return scalar
            case 0x41...0x5A: return Unicode.Scalar(UInt8(scalar.value + 0x20))
            default: return nil
            }
        }
        if properties.numericType == .decimal, let value = properties.numericValue {
            return Unicode.Scalar(UInt8(0x30 + Int(value)))
        }
        if scalar.value == chandrabindu {
            return anusvara
        }
        return scalar
    }

    /// The start of a word's key as it is when the word goes on with another consonant: a final Devanagari nasal,
    /// with or without a virama after it, written as an anusvara, as ``key(for:)`` writes it before a consonant. Nil
    /// when `prefix` doesn't end in a nasal after another letter.
    ///
    /// While "हिन्दी" is typed, it starts "हिन" and "हिन्", but its key is "हिंदी": a search for the start of a word looks
    /// for "हिं" too.
    static func anusvaraForm(ofPrefix prefix: String) -> String? {
        var scalars = Array(prefix.unicodeScalars)
        if scalars.last == virama {
            scalars.removeLast()
        }
        guard scalars.count > 1, let last = scalars.last, devanagariNasals.contains(last.value) else { return nil }
        scalars[scalars.count - 1] = anusvara
        var form = String.UnicodeScalarView()
        form.append(contentsOf: scalars)
        return String(form)
    }

    /// The scalars with each Devanagari nasal that has a virama before another consonant written as an anusvara, as
    /// Hindi writes either way: "हिन्दी" and "हिंदी", "सम्बन्ध" and "संबंध".
    private static func joiningNasals(in scalars: [Unicode.Scalar]) -> String.UnicodeScalarView {
        var key = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            if devanagariNasals.contains(scalars[index].value), index + 2 < scalars.count,
               scalars[index + 1] == virama, devanagariConsonants.contains(scalars[index + 2].value) {
                key.append(anusvara)
                index += 2
            } else {
                key.append(scalars[index])
                index += 1
            }
        }
        return key
    }
}
