/// A name in a definition: ASCII lower camel case, 1 to 48 characters, such as `productID` or `addToCart`.
///
/// Screens, fragments, themes, state keys, sources, alerts, named action lists, parameters and properties are all named
/// by identifiers. The grammar is ASCII letters and digits only, so an identifier can be shown in a diagnostic or
/// written in a log as it is: it can't hold a space, a control character, a bidi override or a look-alike letter.
///
/// Create one from text you don't control with ``init(rawValue:)``, which returns nil for text outside the grammar.
/// A string literal written in Swift must already be valid: an invalid literal is a programming error and traps.
public struct Identifier: RawRepresentable, Hashable, Comparable, Sendable, CustomStringConvertible,
    ExpressibleByStringLiteral {
    /// The most characters an identifier has.
    public static let maximumLength = 48

    /// The identifier's text.
    public let rawValue: String

    /// The identifier with this text, or nil when the text isn't lower camel case of 1 to 48 ASCII characters.
    public init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// The identifier written as a literal. Traps when the literal isn't a valid identifier.
    public init(stringLiteral value: String) {
        precondition(Self.isValid(value), "Not an identifier: lower camel case, 1 to 48 ASCII letters and digits")
        rawValue = value
    }

    /// The identifier's text.
    public var description: String { rawValue }

    /// Whether `lhs` sorts before `rhs`, by their text.
    public static func < (lhs: Identifier, rhs: Identifier) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether `text` is in the grammar: `^[a-z][A-Za-z0-9]{0,47}$`.
    static func isValid(_ text: some StringProtocol) -> Bool {
        ASCII.isLowerCamelCase(Array(text.utf8), maximum: maximumLength)
    }

    /// The JSON Schema pattern of the grammar, the same rule as ``init(rawValue:)``.
    static let pattern = "^[a-z][A-Za-z0-9]{0,47}$"
}
