/// What a setting holds: a switch's state, a number, or text, which is also how a choice's selected option is kept.
///
/// Write values as literals where the type is known: `true`, `0.5`, `"dark"`.
///
/// A value encodes as the plain JSON value it is (`true`, `0.5`, `"dark"`), so an export reads naturally and an older
/// or newer app can read it.
public enum SettingValue: Hashable, Sendable, Codable, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral,
    ExpressibleByIntegerLiteral, ExpressibleByStringLiteral {
    /// A switch's state.
    case bool(Bool)
    /// A number.
    case number(Double)
    /// Text, or the ID of a choice's selected option.
    case text(String)

    /// Creates a switch's state from `true` or `false`.
    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    /// Creates a number from a literal such as `0.5`.
    public init(floatLiteral value: Double) {
        self = .number(value)
    }

    /// Creates a number from a literal such as `3`.
    public init(integerLiteral value: Int) {
        self = .number(Double(value))
    }

    /// Creates text, or a choice's option ID, from a string literal.
    public init(stringLiteral value: String) {
        self = .text(value)
    }

    /// The switch's state; nil when the value isn't one.
    public var boolValue: Bool? {
        if case .bool(let value) = self { value } else { nil }
    }

    /// The number; nil when the value isn't one.
    public var numberValue: Double? {
        if case .number(let value) = self { value } else { nil }
    }

    /// The text or option ID; nil when the value isn't text.
    public var textValue: String? {
        if case .text(let value) = self { value } else { nil }
    }

    /// Reads the plain JSON value a value encodes as: a Boolean, a number or a string.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    /// Writes the value as the plain JSON value it is.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        }
    }
}
