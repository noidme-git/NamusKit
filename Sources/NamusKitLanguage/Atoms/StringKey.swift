/// The key of words in the app's String Catalog: lower camel case parts joined by dots, at most six parts and 128
/// characters, such as `product.addToCart`.
///
/// A definition names words only by key, so every word a person reads goes through the catalog, with its plural
/// variations and translations. No string is ever looked up as a key because of what it holds: a key is always written
/// as the `string` of a ``LocalizedText``.
public struct StringKey: RawRepresentable, Hashable, Comparable, Sendable, CustomStringConvertible,
    ExpressibleByStringLiteral {
    /// The most characters a key has.
    public static let maximumLength = 128

    /// The key's text.
    public let rawValue: String

    /// The key with this text, or nil when it isn't in the grammar.
    public init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// The key written as a literal. Traps when the literal isn't valid.
    public init(stringLiteral value: String) {
        precondition(Self.isValid(value), "Not a string key: lower camel case parts joined by dots")
        rawValue = value
    }

    /// The key's text.
    public var description: String { rawValue }

    /// Whether `lhs` sorts before `rhs`, by their text.
    public static func < (lhs: StringKey, rhs: StringKey) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether `text` is in the grammar.
    static func isValid(_ text: some StringProtocol) -> Bool {
        guard text.utf8.count <= maximumLength else { return false }
        let parts = ASCII.dotSeparatedParts(text)
        return (1...6).contains(parts.count) && parts.allSatisfy { ASCII.isLowerCamelCase($0, maximum: maximumLength) }
    }

    /// The JSON Schema pattern of the grammar; the length is a separate `maxLength`.
    static let pattern = "^[a-z][A-Za-z0-9]*(\\.[a-z][A-Za-z0-9]*){0,5}$"
}
