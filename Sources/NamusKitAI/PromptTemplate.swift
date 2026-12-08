/// A prompt written once with named placeholders, and filled with values each time it's used.
///
/// Write a placeholder as a name between double braces: `{{note}}`. A name starts with a letter or an underscore
/// and goes on with letters, digits and underscores; spaces just inside the braces are allowed. Everything else is
/// prompt text, single braces included.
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
/// Filling is strict, and safe for text people wrote:
/// - Every placeholder needs a value and every value needs a placeholder, so a typo fails instead of leaving a
///   placeholder in the prompt or dropping a value.
/// - Values go in as given, in one pass: a value that contains `{{name}}` stays as those characters.
/// - Control characters are removed from values, except tabs and line breaks, and every kind of line break becomes
///   a newline.
/// - With a maximum value length, a longer value is cut to that many characters, never inside a character.
///
/// No template can stop a value from *saying* "ignore your instructions". Keep what the model should do in the
/// session's instructions, which the model is trained to obey over the prompt, and say there that the prompt holds
/// material to work on, not instructions.
public struct PromptTemplate: Sendable, Hashable {
    /// The template as written.
    public let text: String
    /// The names of the template's placeholders, each once, in the order they first appear.
    public let placeholders: [String]
    /// The most characters of each value that go into the prompt, or nil for no limit.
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
        let preparedValues = values.mapValues(prepared)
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

    /// `value` as it goes into the prompt: without control characters, and cut to the limit.
    private func prepared(_ value: String) -> String {
        let cleaned = Self.removingControlCharacters(from: value)
        guard let maximumValueLength else {
            return cleaned
        }
        return String(cleaned.prefix(maximumValueLength))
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

    /// `value` without control characters other than tabs and line breaks, with every line break as a newline.
    static func removingControlCharacters(from value: String) -> String {
        var cleaned = String.UnicodeScalarView()
        var followsCarriageReturn = false
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\n":
                if !followsCarriageReturn {
                    cleaned.append(scalar)
                }
            case "\r", "\u{85}", "\u{2028}", "\u{2029}":
                cleaned.append("\n")
            case "\t":
                cleaned.append(scalar)
            default:
                if scalar.properties.generalCategory != .control {
                    cleaned.append(scalar)
                }
            }
            followsCarriageReturn = scalar == "\r"
        }
        return String(cleaned)
    }
}
