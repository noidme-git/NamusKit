/// The name a setting is stored, looked up and exported under, such as `"privacy.read-receipts"`.
///
/// A key is chosen by whoever contributes the setting and never changes once the app ships: it's where the person's
/// choice is saved. Namespace keys by their owner, `"<kit or feature>.<setting>"`, so two contributors never pick the
/// same one. Keys are the names of settings, not personal data, so the settings model writes them to its log.
///
/// ```swift
/// let readReceipts: SettingKey = "privacy.read-receipts"
/// ```
public struct SettingKey: RawRepresentable, Hashable, Comparable, Sendable, Codable, ExpressibleByStringLiteral,
    CustomStringConvertible {
    /// The key as text.
    public let rawValue: String

    /// Creates a key from its text.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Creates a key from its text.
    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// Creates a key from a string literal.
    public init(stringLiteral value: String) {
        rawValue = value
    }

    /// Creates a key from the plain string it's encoded as.
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    /// Encodes the key as a plain string.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The key as text.
    public var description: String { rawValue }

    /// Whether the key can name a setting: not empty, and without spaces or line breaks, which a store's key or an
    /// export can't carry reliably.
    public var isValid: Bool {
        !rawValue.isEmpty && !rawValue.contains(where: \.isWhitespace)
    }

    /// Orders keys by their text, as exports list them.
    public static func < (lhs: SettingKey, rhs: SettingKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
