/// A prompt written once with named placeholders, and filled with values each time it's used.
///
/// Write a placeholder as a name between double braces: `{{note}}`. A name starts with an ASCII letter or an
/// underscore and goes on with ASCII letters, digits and underscores; spaces just inside the braces are allowed.
/// Everything else is prompt text, single braces included. To put a literal `{{` in the prompt, pass it in as a value:
/// `Write {{open}}name}} for a placeholder.` filled with `["open": "{{"]`.
///
/// ```swift
/// let summary = try PromptTemplate("""
///     Summarise this note in one sentence:
///
///     {{note}}
///     """, maximumValueLength: 2_000)
///
/// let prompt = try summary.filled(with: ["note": note])
/// ```
///
/// Filling is strict, and cleans the text people wrote:
/// - Every placeholder needs a value and every value needs a placeholder, so a typo fails instead of leaving a
///   placeholder in the prompt or dropping a value.
/// - Values go in as given, in one pass: a value that contains `{{name}}` stays as those characters.
/// - In values, every kind of line break becomes a newline: carriage returns, CR LF pairs, vertical tabs, form feeds,
///   next-line characters, and line and paragraph separators.
/// - Values lose the characters known to hide text or change its order:
///   - control characters other than tabs;
///   - bidirectional embeddings, overrides and isolates (U+202A to U+202E, U+2066 to U+2069);
///   - Unicode tag characters (U+E0000 to U+E007F), which are invisible but readable to a model, except in the flags
///     written with them, England's, Scotland's and Wales's, each a character of its own;
///   - variation selectors that vary nothing, which can spell out hidden text after any character. One selector stays
///     right after a character that stays, as in an emoji's presentation or a keycap; a second in a row never does,
///     and one from the supplement (U+E0100 to U+E01EF) stays only after a CJK ideograph, the only characters it
///     varies.
/// - Every other character stays, invisible ones included, since writing uses them: zero-width joiners and
///   non-joiners join emoji and shape scripts such as Persian and Hindi, and left-to-right and right-to-left marks
///   order mixed scripts.
/// - A character keeps its first scalar and at most 30 more, such as combining marks: the most in a row that Unicode's
///   Stream-Safe Text Format allows. That holds of a value's characters as they read once it's cleaned, where removing
///   a character joins the ones on either side of it too, as marks after a control character join the character
///   before it; marks at a value's start join the prompt's character before it. No writing needs more, and a longer
///   run would hide any length in one character.
/// - With a maximum value length, a value is cut after that many of its characters, never inside one, counting only
///   those that keep something once cleaned. So a value takes at most 31 scalars for each character of the limit, and
///   the rest of a longer value isn't read.
///
/// No template can stop a value from *saying* "ignore your instructions". Keep what the model should do in the
/// session's instructions, which the model is trained to obey over the prompt, and say there that the prompt holds
/// material to work on, not instructions.
public struct PromptTemplate: Sendable, Hashable {
    /// The template as written.
    public let text: String
    /// The names of the template's placeholders, each once, in the order they first appear.
    public let placeholders: [String]
    /// The most characters of each value that go into the prompt, each of at most 31 Unicode scalars, or nil for no
    /// limit.
    public let maximumValueLength: Int?

    private let parts: [Part]

    /// Reads a template.
    ///
    /// - Parameters:
    ///   - text: The prompt, with placeholders such as `{{note}}`.
    ///   - maximumValueLength: The most characters of each value to put in the prompt, or nil for no limit.
    /// - Throws: ``AIError/invalidTemplate`` when a placeholder isn't closed, a placeholder's name isn't valid, or
    ///   the limit isn't positive.
    public init(_ text: String, maximumValueLength: Int? = nil) throws(AIError) {
        if let maximumValueLength, maximumValueLength < 1 {
            throw .invalidTemplate
        }
        let parts = try Self.parts(of: text)
        var placeholders: [String] = []
        for case .placeholder(let name) in parts where !placeholders.contains(name) {
            placeholders.append(name)
        }
        self.text = text
        self.placeholders = placeholders
        self.maximumValueLength = maximumValueLength
        self.parts = parts
    }

    /// The prompt, with each placeholder replaced by its value.
    ///
    /// - Parameter values: A value for each placeholder, by name.
    /// - Returns: The prompt to send.
    /// - Throws: ``AIError/missingValue(placeholder:)`` when a placeholder has no value, and
    ///   ``AIError/unexpectedValue(placeholder:)`` when a value has no placeholder.
    public func filled(with values: [String: String]) throws(AIError) -> String {
        for name in placeholders where values[name] == nil {
            throw .missingValue(placeholder: name)
        }
        for name in values.keys.sorted() where !placeholders.contains(name) {
            throw .unexpectedValue(placeholder: name)
        }
        let preparedValues = values.mapValues { Self.cleaned($0, cutAfter: maximumValueLength) }
        var prompt = ""
        for part in parts {
            switch part {
            case .text(let text):
                prompt += text
            case .placeholder(let name):
                prompt += preparedValues[name, default: ""]
            }
        }
        return prompt
    }
}

extension PromptTemplate {
    /// A run of prompt text, or a placeholder.
    private enum Part: Sendable, Hashable {
        case text(String)
        case placeholder(String)
    }

    /// `text` split into prompt text and placeholders.
    private static func parts(of text: String) throws(AIError) -> [Part] {
        let scalars = text.unicodeScalars
        var parts: [Part] = []
        var textStart = scalars.startIndex
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let next = scalars.index(after: index)
            guard scalars[index] == "{", next < scalars.endIndex, scalars[next] == "{" else {
                index = next
                continue
            }
            let nameStart = scalars.index(after: next)
            guard let nameEnd = closingBraces(in: scalars, from: nameStart) else {
                throw .invalidTemplate
            }
            let name = trimmingBlanks(scalars[nameStart..<nameEnd])
            guard isValidName(name) else {
                throw .invalidTemplate
            }
            if textStart < index {
                parts.append(.text(String(scalars[textStart..<index])))
            }
            parts.append(.placeholder(String(name)))
            index = scalars.index(nameEnd, offsetBy: 2)
            textStart = index
        }
        if textStart < scalars.endIndex {
            parts.append(.text(String(scalars[textStart...])))
        }
        return parts
    }

    /// Where the first `}}` at or after `start` begins, or nil if there's none.
    private static func closingBraces(in scalars: String.UnicodeScalarView, from start: String.Index) -> String.Index? {
        var index = start
        while index < scalars.endIndex {
            let next = scalars.index(after: index)
            if scalars[index] == "}", next < scalars.endIndex, scalars[next] == "}" {
                return index
            }
            index = next
        }
        return nil
    }

    /// `name` without the spaces and tabs around it.
    private static func trimmingBlanks(_ name: Substring.UnicodeScalarView) -> Substring.UnicodeScalarView {
        let isBlank: (Unicode.Scalar) -> Bool = { $0 == " " || $0 == "\t" }
        var trimmed = name.drop(while: isBlank)
        while let last = trimmed.last, isBlank(last) {
            trimmed = trimmed.dropLast()
        }
        return trimmed
    }

    /// Whether `name` starts with a letter or an underscore and goes on with letters, digits and underscores.
    private static func isValidName(_ name: Substring.UnicodeScalarView) -> Bool {
        let isLetter: (Unicode.Scalar) -> Bool = { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }
        guard let first = name.first, first == "_" || isLetter(first) else {
            return false
        }
        return name.allSatisfy { $0 == "_" || isLetter($0) || ("0"..."9").contains($0) }
    }

    /// The first scalar of a flag written with tag characters.
    private static let blackFlag: Unicode.Scalar = "\u{1F3F4}"

    /// `value` with every line break as a newline, without the characters known to hide text or change its order, and
    /// each of its characters, as they read once it's cleaned, no longer than `CleanedValue.longestCharacter`; with a
    /// `limit`, cut after that many of its characters that keep something, where reading stops.
    static func cleaned(_ value: String, cutAfter limit: Int? = nil) -> String {
        var cleaned = CleanedValue()
        var keptCharacters = 0
        for character in value {
            if let limit, keptCharacters == limit {
                break
            }
            if append(character, to: &cleaned) {
                keptCharacters += 1
            }
        }
        return String(cleaned.text)
    }

    /// Appends to `cleaned` what stays of `character`, and returns whether anything did: a newline for a line break,
    /// a flag written with tag characters whole while it's a character of its own, and otherwise the scalars
    /// `isKept(_:)` keeps and each variation selector that varies the scalar just before it. Once the character they
    /// join holds `CleanedValue.longestCharacter` scalars, the rest of `character` is dropped.
    ///
    /// A character holds its base and every selector after it, so a run of selectors, which can spell out hidden text,
    /// is one character. A selector at the start of a value or after a line break is a character of its own, with
    /// nothing to vary.
    private static func append(_ character: Character, to cleaned: inout CleanedValue) -> Bool {
        if character.isNewline {
            return cleaned.append("\n", beginsCharacter: true)
        }
        // Joined to the character before it, a flag is no flag, and its tags would only be hidden text.
        let isFlag = isTaggedFlag(character) && cleaned.startsCharacter(with: blackFlag, beginsCharacter: true)
        var keptAny = false
        // The scalar a selector would vary: the one just before it, if that one stays and isn't a selector itself.
        var base: Unicode.Scalar?
        for (offset, scalar) in character.unicodeScalars.enumerated() {
            let stays: Bool
            if isFlag {
                stays = true
            } else if scalar.properties.isVariationSelector {
                stays = base.map { canVary($0, with: scalar) } ?? false
                base = nil
            } else {
                stays = isKept(scalar)
                base = stays ? scalar : nil
            }
            guard stays else {
                cleaned.skip()
                continue
            }
            guard cleaned.append(scalar, beginsCharacter: offset == 0) else {
                break
            }
            keptAny = true
        }
        return keptAny
    }

    /// Whether `selector` can vary `base`. A selector from the supplement (U+E0100 to U+E01EF) varies only CJK
    /// ideographs. The others vary emoji, symbols and letters of several scripts, so any base is allowed one.
    private static func canVary(_ base: Unicode.Scalar, with selector: Unicode.Scalar) -> Bool {
        guard (0xE0100...0xE01EF).contains(selector.value) else {
            return true
        }
        return base.properties.isUnifiedIdeograph
    }

    /// Whether `scalar` stays in a value: anything but a control character other than a tab, a bidirectional
    /// embedding, override or isolate, or a tag character. Variation selectors are left to `append(_:to:)`.
    private static func isKept(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09:
            true
        case 0x202A...0x202E, 0x2066...0x2069, 0xE0000...0xE007F:
            false
        default:
            scalar.properties.generalCategory != .control
        }
    }

    /// The subdivisions whose flags Unicode recommends for general use, by code: England, Scotland and Wales. Any
    /// other tag sequence shows as a plain black flag, so its tags would only be hidden text.
    private static let taggedFlagSubdivisions: Set<String> = ["gbeng", "gbsct", "gbwls"]

    /// Whether `character` is one of the flags written with tag characters: a black flag, a subdivision's code as
    /// tags, and a cancel tag.
    private static func isTaggedFlag(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard scalars.first == "\u{1F3F4}", scalars.last == "\u{E007F}", scalars.count > 2 else {
            return false
        }
        let tags = scalars.dropFirst().dropLast()
        guard tags.allSatisfy({ (0xE0020...0xE007E).contains($0.value) }) else {
            return false
        }
        let code = String(String.UnicodeScalarView(tags.compactMap { Unicode.Scalar($0.value - 0xE0000) }))
        return taggedFlagSubdivisions.contains(code)
    }
}

/// A value as cleaning keeps it, a scalar at a time, whose characters, as the kept text reads them, hold at most
/// `longestCharacter` scalars each, also where removing a scalar joins two characters of the value.
///
/// While nothing is removed, the value's own characters show where the kept text's begin. Once a scalar is removed or
/// dropped, what's left on either side of it may join, so Unicode's rules decide, as `String` applies them, until a
/// character of the value starts one of the text's again.
private struct CleanedValue {
    /// The most scalars a character keeps: its first, and 30 more, the most combining marks in a row that Unicode's
    /// Stream-Safe Text Format allows.
    static let longestCharacter = 31

    /// The scalars kept.
    private(set) var text = String.UnicodeScalarView()
    /// The scalars of the text's last character.
    private var lastCharacter: [Unicode.Scalar] = []
    /// Whether the text reads, from its last character's start, as the value does from the start of one of its
    /// characters, so the value's characters show where the text's begin.
    private var readsAsTheValue = true
    /// Whether the value's scalar just before the next one was removed or dropped.
    private var followsRemoved = false

    /// Notes that the value's next scalar is removed.
    mutating func skip() {
        followsRemoved = true
    }

    /// Whether `scalar` would start a character of the text, rather than join its last one.
    ///
    /// - Parameters:
    ///   - scalar: A scalar of the value that stays.
    ///   - beginsCharacter: Whether it's the first scalar of one of the value's characters.
    func startsCharacter(with scalar: Unicode.Scalar, beginsCharacter: Bool) -> Bool {
        if lastCharacter.isEmpty {
            return true
        }
        if readsAsTheValue, !followsRemoved {
            return beginsCharacter
        }
        var joined = String.UnicodeScalarView(lastCharacter)
        joined.append(scalar)
        return String(joined).count > 1
    }

    /// Appends `scalar`, unless it would join a character that holds `longestCharacter` scalars already: then it's
    /// dropped.
    ///
    /// - Parameters:
    ///   - scalar: A scalar of the value that stays.
    ///   - beginsCharacter: Whether it's the first scalar of one of the value's characters.
    /// - Returns: Whether it was appended.
    mutating func append(_ scalar: Unicode.Scalar, beginsCharacter: Bool) -> Bool {
        if startsCharacter(with: scalar, beginsCharacter: beginsCharacter) {
            lastCharacter.removeAll(keepingCapacity: true)
            readsAsTheValue = beginsCharacter
        } else if lastCharacter.count == Self.longestCharacter {
            followsRemoved = true
            return false
        } else if followsRemoved {
            readsAsTheValue = false
        }
        lastCharacter.append(scalar)
        text.append(scalar)
        followsRemoved = false
        return true
    }
}
