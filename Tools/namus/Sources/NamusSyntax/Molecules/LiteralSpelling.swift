/// How the canonical format writes a literal and a comment (spec 6.9), from the token as the source wrote it.
///
/// A string's text segments are put in NFC, then each character is written as itself, except the characters the
/// table of 6.9 escapes. A joiner or a variation selector keeps the form the source gave it, raw or an escape, so
/// formatting never turns a visible escape into an invisible character. A duration is written in the largest unit
/// that divides it. A number is written as it is, so it has no spelling here.
package enum LiteralSpelling {
    /// The string literal `token` as the canonical format writes it, quotes included; nil when `token` is no string
    /// literal the reader accepts.
    package static func string(_ token: Token, in bytes: [UInt8]) -> String? {
        guard token.kind == .stringLiteral,
              let parts = parts(StringLiteralReading.readString(in: bytes, at: token.range.lowerBound))
        else { return nil }
        let text = token.range.lowerBound + 1..<token.range.upperBound - 1
        var writer = TextWriter(escapedForms: escapedForms(in: bytes, text), inBlock: false)
        writer.write(parts)
        return "\"" + writer.lines.joined() + "\""
    }

    /// The lines of the value of the block string literal `token`, each as the canonical format writes it, without
    /// its indentation and line end: the parts of the value between its U+000A characters, so a value that ends
    /// with U+000A has an empty last line, and the empty value has none. Nil when `token` is no block string literal
    /// the reader accepts.
    package static func blockStringLines(_ token: Token, in bytes: [UInt8]) -> [String]? {
        guard token.kind == .blockStringLiteral,
              let parts = parts(StringLiteralReading.readBlockString(in: bytes, at: token.range.lowerBound))
        else { return nil }
        let text = token.range.lowerBound + 3..<token.range.upperBound - 3
        var writer = TextWriter(escapedForms: escapedForms(in: bytes, text), inBlock: true)
        writer.write(parts)
        return writer.lines
    }

    /// The value of the string literal `token`, each text segment in NFC and each interpolation as `{` its path
    /// `}`: what imports sort by (6.10). Nil when `token` is no string literal the reader accepts.
    package static func value(_ token: Token, in bytes: [UInt8]) -> String? {
        guard token.kind == .stringLiteral,
              let parts = parts(StringLiteralReading.readString(in: bytes, at: token.range.lowerBound))
        else { return nil }
        return parts.map { part in
            switch part {
            case .text(let text): String(String.UnicodeScalarView(nfc(text)))
            case .interpolation(let path): "{" + path + "}"
            }
        }.joined()
    }

    /// The duration literal `token` as the canonical format writes it: `0s` for zero, and any other value in the
    /// largest of `h`, `m` and `s` that divides it in seconds. A duration over the limit of 4.11.3 is written as it
    /// is.
    package static func duration(_ token: Token, in bytes: [UInt8]) -> String {
        let written = bytes[token.range]
        let asWritten = String(decoding: written, as: UTF8.self)
        guard token.kind == .durationLiteral, let unit = written.last,
              let perUnit = NumberRunReading.secondsPerUnit[unit], written.count <= 9
        else { return asWritten }
        let seconds = written.dropLast().reduce(0) { $0 * 10 + Int($1 - ASCII.zero) } * perUnit
        guard seconds <= NumberRunReading.longestDuration else { return asWritten }
        guard seconds > 0 else { return "0s" }
        guard let largest = NumberRunReading.secondsPerUnit.sorted(by: { $0.value > $1.value })
            .first(where: { seconds % $0.value == 0 })
        else { return asWritten }
        return String(seconds / largest.value) + String(Character(Unicode.Scalar(largest.key)))
    }

    /// A comment's text, from its `//`, as the canonical format writes it: in NFC, with the spaces and tabs at its
    /// end removed.
    package static func comment(_ text: String) -> String {
        var scalars = nfc(text)
        while let last = scalars.last, last == " " || last == "\t" { scalars.removeLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    /// A text segment as 6.9 writes it inside a string, with every joiner and variation selector raw: how a parse
    /// vector's outline writes a block string's value (12.1.1).
    static func segment(_ text: String) -> String {
        var writer = TextWriter(escapedForms: [], inBlock: false)
        writer.write([.text(text)])
        return writer.lines.joined()
    }

    // MARK: - Reading

    /// A part of a literal's value.
    private enum Part {
        /// Text, with each escape replaced, before NFC.
        case text(String)
        /// An interpolation's path as written.
        case interpolation(String)
    }

    /// The parts of the value that reading a literal gave, or nil when the reader refused it.
    private static func parts(_ outcome: StringLiteralReading.Outcome) -> [Part]? {
        guard case .literal(_, let value) = outcome else { return nil }
        return value.parts.map { part in
            switch part {
            case .text(let text): .text(text)
            case .interpolation(let path, _): .interpolation(path)
            }
        }
    }

    /// For each default-ignorable character that 4.3 allows raw (a joiner, a variation selector, a tag) in the
    /// literal's `text`, in order, whether the source writes it as an escape.
    private static func escapedForms(in bytes: [UInt8], _ text: Range<Int>) -> [Bool] {
        var forms: [Bool] = []
        var offset = text.lowerBound
        while offset < text.upperBound {
            if bytes[offset] == ASCII.backslash,
               case .scalar(let scalar, let next) = StringLiteralReading.readEscape(
                   in: bytes, at: offset, before: text.upperBound, rule: "4.11.4") {
                if CharacterClasses.isAllowedRawInString(scalar.value) { forms.append(true) }
                offset = next
            } else {
                let step = UTF8Decoding.step(in: bytes, at: offset)
                if let scalar = step.scalar, CharacterClasses.isAllowedRawInString(scalar) { forms.append(false) }
                offset += step.length
            }
        }
        return forms
    }

    /// The NFC form of `text`'s scalars (4.4).
    private static func nfc(_ text: String) -> [Unicode.Scalar] {
        Normalization.nfc(text.unicodeScalars.map(\.value)).compactMap(Unicode.Scalar.init)
    }

    // MARK: - Writing

    /// Writes a value's parts as 6.9 writes them: on one line in a string, and line by line in a block string.
    private struct TextWriter {
        /// Whether the value is a block string's, where U+000A ends a line.
        let inBlock: Bool
        /// The lines written: a string has one, and a block string one for each line of its value.
        private(set) var lines: [String] = []
        /// The forms of the joiners and variation selectors still to write, in order: true for an escape.
        private var escapedForms: IndexingIterator<[Bool]>
        /// How many unescaped `"` end the line being written.
        private var quoteRun = 0

        init(escapedForms: [Bool], inBlock: Bool) {
            self.escapedForms = escapedForms.makeIterator()
            self.inBlock = inBlock
        }

        /// Writes `parts`, each text segment put in NFC first.
        mutating func write(_ parts: [Part]) {
            lines = inBlock && parts.isEmpty ? [] : [""]
            for part in parts {
                switch part {
                case .text(let text):
                    for scalar in LiteralSpelling.nfc(text) { write(scalar) }
                case .interpolation(let path):
                    append("{" + path + "}")
                }
            }
            guard inBlock else { return }
            for index in lines.indices where lines[index].unicodeScalars.last == " " {
                lines[index] = String(lines[index].unicodeScalars.dropLast()) + "\\u{20}"
            }
        }

        /// Writes one character of a text segment.
        private mutating func write(_ scalar: Unicode.Scalar) {
            switch scalar {
            case "\n" where inBlock:
                lines.append("")
                quoteRun = 0
            case "\"" where inBlock && quoteRun < 2:
                lines[lines.count - 1] += "\""
                quoteRun += 1
            case "\"": append("\\\"")
            case "\\": append("\\\\")
            case "{": append("\\{")
            case "\n": append("\\n")
            case "\t": append("\\t")
            default: append(spelled(scalar))
            }
        }

        /// Adds `text`, which ends with no unescaped `"`, to the line being written.
        private mutating func append(_ text: String) {
            lines[lines.count - 1] += text
            quoteRun = 0
        }

        /// Any other character: itself when it may stand as itself in a string (4.2, 4.3), else an escape, and a
        /// joiner or a variation selector in the form the source gave it.
        private mutating func spelled(_ scalar: Unicode.Scalar) -> String {
            let value = scalar.value
            let escape = "\\u{" + String(value, radix: 16) + "}"
            if CharacterClasses.isAllowedRawInString(value) {
                return escapedForms.next() == true ? escape : String(scalar)
            }
            let mayStand = value != 0x0D && !CharacterClasses.isForbidden(value)
                && !CharacterClasses.isDefaultIgnorable(value)
            return mayStand ? String(scalar) : escape
        }
    }
}
