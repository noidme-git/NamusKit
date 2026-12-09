/// The type of a node: the Swift type name of the component it creates, such as `ListRow`, `PriceText` or `VStack`,
/// or `app.` and the name of a component an app registers from its own Swift, such as `app.VideoView`.
///
/// The name is upper camel case, 1 to 48 ASCII characters after the optional `app.`. Which names exist is up to the
/// ``Vocabulary``: the language itself knows only `ForEach`, `DataPhase` and `Fragment`.
public struct ComponentType: RawRepresentable, Hashable, Comparable, Sendable, CustomStringConvertible,
    ExpressibleByStringLiteral {
    /// The prefix of components an app registers from its own Swift.
    public static let appPrefix = "app."

    /// The type's text.
    public let rawValue: String

    /// Whether the component is one an app registers from its own Swift, rather than a kit's.
    public var isAppComponent: Bool { rawValue.hasPrefix(Self.appPrefix) }

    /// The component type with this text, or nil when it isn't upper camel case, optionally after `app.`.
    public init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    /// The component type written as a literal. Traps when the literal isn't valid.
    public init(stringLiteral value: String) {
        precondition(Self.isValid(value), "Not a component type: upper camel case, optionally after app.")
        rawValue = value
    }

    /// The type's text.
    public var description: String { rawValue }

    /// Whether `lhs` sorts before `rhs`, by their text.
    public static func < (lhs: ComponentType, rhs: ComponentType) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The repeating list of a collection's items: its `content` slot is drawn once per item.
    public static let forEach: ComponentType = "ForEach"
    /// The switch over a data source's phase: its `loading`, `loaded`, `empty` and `failed` slots.
    public static let dataPhase: ComponentType = "DataPhase"
    /// A fragment's node tree, inserted in place with its parameters.
    public static let fragment: ComponentType = "Fragment"

    /// Whether `text` is in the grammar: `^(app\.)?[A-Z][A-Za-z0-9]{0,47}$`.
    static func isValid(_ text: some StringProtocol) -> Bool {
        var bytes = Array(text.utf8)[...]
        if text.hasPrefix(appPrefix) { bytes = bytes.dropFirst(appPrefix.utf8.count) }
        return ASCII.isUpperCamelCase(bytes, maximum: Identifier.maximumLength)
    }

    /// The JSON Schema pattern of the grammar.
    static let pattern = "^(app\\.)?[A-Z][A-Za-z0-9]{0,47}$"
}
