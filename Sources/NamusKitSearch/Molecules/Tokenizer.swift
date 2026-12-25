import Foundation
import NamusKitCore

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
/// A key is the token folded as NamusKitCore's `TextFolding` folds text for every kit, in no language's case rules,
/// without the spaces, controls and ASCII other than a-z and 0-9 that a compatibility form can bring: "⑴" folds to
/// "(1)", and its key is "1". The fold ignores case, accents and width ("Café" is "cafe", "Straße" is "strasse"), and
/// what keyboards type differently for one word, such as "हिन्दी" and "हिंदी", or "२०२४" and "2024". So a list a
/// screen filters matches what the index does.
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
        var key = String.UnicodeScalarView()
        for scalar in TextFolding.fold(token, locale: nil).unicodeScalars where isKept(scalar) {
            key.append(scalar)
        }
        return String(key)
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
        // What a word is, the kits' one rule, as a search at the start of a word reads it too.
        switch TextFolding.wordRole(of: first) {
        case .part: return .wordPart
        case .alone: return .standalone
        case .between: return .separator
        }
    }

    // MARK: - Keys

    /// Whether a scalar of a folded token stays in its key: what FTS5's `ascii` tokenizer reads as part of one token.
    /// Spaces a compatibility form can bring, and ASCII punctuation, would split the key.
    private static func isKept(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .spaceSeparator, .lineSeparator, .paragraphSeparator:
            return false
        default:
            break
        }
        guard scalar.isASCII else { return true }
        switch scalar.value {
        case 0x30...0x39, 0x61...0x7A: return true
        default: return false
        }
    }
}
