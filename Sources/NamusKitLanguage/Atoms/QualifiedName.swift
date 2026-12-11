/// Identifiers joined by dots, one to four of them: `shop.product`, `message.send`, `places.share.start`.
///
/// A qualified name names something that lives in a namespace: a data source in a data file (`shop.product` is the
/// source `product` in `data/shop.namus.json`), an endpoint, a capability or a data provider. For a capability or a
/// provider, the first part names the area that owns it (`message`, `purchase`); `app` is kept for the ones an app's
/// own Swift registers.
public struct QualifiedName: RawRepresentable, Hashable, Comparable, Sendable, CustomStringConvertible,
    ExpressibleByStringLiteral {
    /// The most identifiers a qualified name joins.
    public static let maximumParts = 4

    /// The name's text, its parts joined by dots.
    public let rawValue: String

    /// The identifiers the name is made of, in order.
    public var parts: [Identifier] {
        rawValue.split(separator: ".").compactMap { Identifier(rawValue: String($0)) }
    }

    /// The first part: the file, area or namespace the name lives in.
    public var namespace: Identifier { parts[0] }

    /// The last part: the name within its namespace.
    public var member: Identifier { parts[parts.count - 1] }

    /// The qualified name with this text, or nil when the text isn't one to four identifiers joined by dots.
    public init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// The qualified name made of `parts`, or nil when there are none or more than four.
    public init?(_ parts: [Identifier]) {
        self.init(rawValue: parts.map(\.rawValue).joined(separator: "."))
    }

    /// The qualified name written as a literal. Traps when the literal isn't valid.
    public init(stringLiteral value: String) {
        precondition(Self.isValid(value), "Not a qualified name: one to four identifiers joined by dots")
        rawValue = value
    }

    /// The name's text.
    public var description: String { rawValue }

    /// Whether `lhs` sorts before `rhs`, by their text.
    public static func < (lhs: QualifiedName, rhs: QualifiedName) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether `text` is in the grammar.
    static func isValid(_ text: some StringProtocol) -> Bool {
        let parts = ASCII.dotSeparatedParts(text)
        return (1...maximumParts).contains(parts.count)
            && parts.allSatisfy { ASCII.isLowerCamelCase($0, maximum: Identifier.maximumLength) }
    }

    /// The JSON Schema pattern of the grammar.
    static let pattern = "^[a-z][A-Za-z0-9]{0,47}(\\.[a-z][A-Za-z0-9]{0,47}){0,3}$"
}
