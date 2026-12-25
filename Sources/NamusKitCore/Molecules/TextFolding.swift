import Foundation

/// How the kits fold text to match what a person types against what an app shows: the one fold, for an on-device
/// index and for a list a screen filters, so a word matches however a keyboard typed it, wherever it's searched.
///
/// A folded text ignores case, accents and width ("Café" is "cafe", "ＨＥＬＬＯ" is "hello", "Straße" is "strasse"),
/// and what keyboards type differently for one word:
///
/// - compatibility forms are plain letters ("ﬁ" is "fi"), and a vowel sign typed in two parts is the one sign (Tamil
///   "கொ", Telugu "కై");
/// - invisible formatting, such as joiners, direction marks and a soft hyphen, is left out, as are variation selectors,
///   skin tones and keycaps ("👍🏽" is "👍", "❤️" is "❤");
/// - a nukta is left out ("ज़िंदगी" is "जिंदगी"), and in Devanagari a chandrabindu is an anusvara ("चाँद" is "चांद"),
///   as is a nasal with a virama before another consonant ("हिन्दी" is "हिंदी");
/// - digits in any script are 0–9 ("२०२४" is "2024").
///
/// Spaces, line breaks and punctuation stay as they are, so folded text splits into words as the text did. Pure value
/// code: it doesn't log.
package enum TextFolding {
    /// `text` folded, in `locale`'s language for case, or in no language's when it's nil, as an index that must fold
    /// the same way for everyone does.
    package static func fold(_ text: some StringProtocol, locale: Locale?) -> String {
        // Most words are plain ASCII letters and digits, which only need lowercasing.
        if locale == nil, text.utf8.allSatisfy({ $0 < 0x80 }) {
            return text.lowercased()
        }
        var folded = String.UnicodeScalarView()
        joinNasals(in: foldedScalars(of: text, locale: locale)) { _, scalar in folded.append(scalar) }
        return String(folded)
    }

    /// One character of a text, folded, and where it is in the text.
    package struct Piece: Sendable, Hashable {
        /// The character folded: often one character, sometimes none ("\u{200D}") or several ("ﬁ" is "fi").
        package var folded: String
        /// Where the character is in the text it came from.
        package var source: Range<String.Index>
    }

    /// `text` folded one character at a time, each piece with the range of the character it came from, so what's found
    /// in folded text can be pointed to in the text as it was given. The pieces, joined, are what
    /// ``fold(_:locale:)`` makes of `text`, in the same `locale`.
    ///
    /// A piece is the character folded alone, except where the fold reads it with the character before it: a mark that
    /// starts a character, as one can after a line break, is folded after that character, and a nasal and the virama
    /// after it, written as an anusvara because a consonant follows in the next character, are the nasal's piece.
    ///
    /// - Parameters:
    ///   - text: The text, or the part of a text that's folded (`text[...]` for all of it): the ranges are in the
    ///     text it's part of.
    ///   - locale: The language whose case rules apply, or nil for none, as for ``fold(_:locale:)``.
    package static func pieces(of text: Substring, locale: Locale?) -> [Piece] {
        var scalars: [Unicode.Scalar] = []
        var owners: [Int] = []
        var sources: [Range<String.Index>] = []
        var index = text.startIndex
        var previous: Character?
        for character in text {
            let next = text.utf8.index(index, offsetBy: character.utf8.count)
            let piece = sources.count
            sources.append(index..<next)
            if locale == nil, character.isASCII {
                // As the fold reads plain ASCII text.
                for scalar in character.lowercased().unicodeScalars {
                    scalars.append(scalar)
                    owners.append(piece)
                }
            } else {
                for scalar in foldedScalars(of: character, after: previous, locale: locale) {
                    scalars.append(scalar)
                    owners.append(piece)
                }
            }
            previous = character
            index = next
        }
        var folded = Array(repeating: String.UnicodeScalarView(), count: sources.count)
        joinNasals(in: scalars) { position, scalar in folded[owners[position]].append(scalar) }
        return zip(folded, sources).map { Piece(folded: String($0), source: $1) }
    }

    /// Whether a folded text holds a folded word a person typed, anywhere in it: matched character code by character
    /// code rather than letter by letter, so a word typed part-way through a joined letter, such as "हिन्" before the
    /// "द" that joins it, finds "हिन्दी", which folds to "हिंदी" (see ``anusvaraForm(ofPrefix:)``).
    package static func finds(_ typedWord: String, in foldedText: String) -> Bool {
        forms(ofTyped: typedWord).contains { foldedText.unicodeScalars.firstRange(of: $0.unicodeScalars) != nil }
    }

    /// Whether a folded text holds a folded word a person typed where a word of the text starts, matched as
    /// ``finds(_:in:)`` matches it: "bike" is found in "e-bike", but "cycle" isn't found in "bicycle".
    ///
    /// A word starts at the text's start, after a character that's no part of a word, and at a character that's a
    /// word of its own (see ``WordRole``). So in a script written without spaces between words, such as Chinese,
    /// Japanese or Thai, a word is found anywhere in a sentence, and an emoji right after a word is found too.
    package static func findsAtWordStart(_ typedWord: String, in foldedText: String) -> Bool {
        let forms = forms(ofTyped: typedWord)
        let scalars = foldedText.unicodeScalars
        var before: WordRole?
        for index in foldedText.indices {
            let role = wordRole(of: scalars[index])
            if before != .part || role == .alone,
               forms.contains(where: { scalars[index...].starts(with: $0.unicodeScalars) }) {
                return true
            }
            before = role
        }
        return false
    }

    /// The start of a typed word as it's folded once the word goes on with another consonant: a final Devanagari
    /// nasal, with or without a virama after it, written as an anusvara. Nil when `prefix` doesn't end in a nasal
    /// after another letter.
    ///
    /// While "हिन्दी" is typed, it starts "हिन" and "हिन्", but it folds to "हिंदी": a search for the start of a word
    /// looks for "हिं" too.
    package static func anusvaraForm(ofPrefix prefix: String) -> String? {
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

    // MARK: Words

    /// What a character is to the words of a text: the kits' one rule of what a word is, for an index that reads
    /// text as words and for a search at the start of a word.
    package enum WordRole: Sendable {
        /// Part of a word, which runs on through the parts of words after it: a letter, a digit or a private-use
        /// character, with the marks written on it.
        case part
        /// A word of its own: an emoji, or a letter of a script written without spaces between words (Chinese,
        /// Japanese, Thai, Lao, Khmer and Myanmar), so such a script is read a character at a time.
        case alone
        /// Between words: spaces, punctuation, and symbols other than emoji.
        case between
    }

    /// The role in a text's words of a character that starts with `scalar`, the first of its character codes that
    /// isn't invisible formatting.
    package static func wordRole(of scalar: Unicode.Scalar) -> WordRole {
        let properties = scalar.properties
        // Unicode counts digits, "#" and "*" as emoji too, as keycaps start with them; they're read as what they are.
        if !scalar.isASCII, properties.isEmoji {
            return .alone
        }
        switch properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return isWrittenWithoutSpaces(scalar) ? .alone : .part
        case .decimalNumber, .letterNumber, .otherNumber, .privateUse:
            return .part
        default:
            return .between
        }
    }

    /// A typed word as it's looked for: as it is, and with a final Devanagari nasal written as an anusvara when it
    /// ends in one (see ``anusvaraForm(ofPrefix:)``).
    private static func forms(ofTyped typedWord: String) -> [String] {
        [typedWord] + [anusvaraForm(ofPrefix: typedWord)].compactMap { $0 }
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

    // MARK: Internals

    private static let nuktas: Set<UInt32> = [0x093C, 0x09BC, 0x0A3C, 0x0ABC, 0x0B3C, 0x0C3C, 0x0CBC]
    private static let skinTones: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF
    private static let chandrabindu: UInt32 = 0x0901
    private static let anusvara: Unicode.Scalar = "\u{0902}"
    private static let virama: Unicode.Scalar = "\u{094D}"
    /// ङ ञ ण न म
    private static let devanagariNasals: Set<UInt32> = [0x0919, 0x091E, 0x0923, 0x0928, 0x092E]
    /// क to ह
    private static let devanagariConsonants: ClosedRange<UInt32> = 0x0915...0x0939

    /// The scalars of `text` once folded, before nasals are joined.
    private static func foldedScalars(of text: some StringProtocol, locale: Locale?) -> [Unicode.Scalar] {
        let folded = String(text)
            .precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            // Folding can split a vowel sign in two again.
            .precomposedStringWithCompatibilityMapping
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(folded.unicodeScalars.count)
        for scalar in folded.unicodeScalars {
            if let kept = foldedForm(of: scalar) {
                scalars.append(kept)
            }
        }
        return scalars
    }

    /// The scalars of `character` once folded as they are in a text, after `previous`: a character that starts with a
    /// mark, which only a line break, another control or the start of the text comes before, is folded after the
    /// character before it, as folding drops an accent there that it keeps at the start of a text.
    private static func foldedScalars(
        of character: Character,
        after previous: Character?,
        locale: Locale?
    ) -> [Unicode.Scalar] {
        guard let previous, let first = character.unicodeScalars.first, marks.contains(first.properties.generalCategory)
        else {
            return foldedScalars(of: String(character), locale: locale)
        }
        let context = foldedScalars(of: String(previous), locale: locale)
        let folded = foldedScalars(of: String(previous) + String(character), locale: locale)
        guard folded.starts(with: context) else { return foldedScalars(of: String(character), locale: locale) }
        return Array(folded.dropFirst(context.count))
    }

    private static let marks: Set<Unicode.GeneralCategory> = [.nonspacingMark, .spacingMark, .enclosingMark]

    /// What a scalar of folded text is once folded, or nil when the fold leaves it out.
    private static func foldedForm(of scalar: Unicode.Scalar) -> Unicode.Scalar? {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .format, .enclosingMark:
            // Joiners, direction marks, a soft hyphen, and keycaps.
            return nil
        default:
            break
        }
        if properties.isVariationSelector || skinTones.contains(scalar.value) || nuktas.contains(scalar.value) {
            return nil
        }
        if scalar.isASCII {
            // A compatibility form can bring back an uppercase letter.
            switch scalar.value {
            case 0x41...0x5A: return Unicode.Scalar(UInt8(scalar.value + 0x20))
            default: return scalar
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

    /// Gives `keep` the scalars, each with its position in `scalars`, with each Devanagari nasal that has a virama
    /// before another consonant written as an anusvara at the nasal's position, as Hindi writes either way: "हिन्दी"
    /// and "हिंदी", "सम्बन्ध" and "संबंध".
    private static func joinNasals(
        in scalars: [Unicode.Scalar],
        keep: (_ position: Int, _ scalar: Unicode.Scalar) -> Void
    ) {
        var index = 0
        while index < scalars.count {
            if devanagariNasals.contains(scalars[index].value), index + 2 < scalars.count,
               scalars[index + 1] == virama, devanagariConsonants.contains(scalars[index + 2].value) {
                keep(index, anusvara)
                index += 2
            } else {
                keep(index, scalars[index])
                index += 1
            }
        }
    }
}
