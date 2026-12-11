/// A piece of state an app or a screen declares: its type, its first value, and the bounds every write is held to.
///
/// Written as `{"type": "integer", "initial": 1, "range": [1, 20]}`. A write that breaks the declaration is refused:
/// a value out of range, a string too long, or the wrong type.
public struct StateDeclaration: Hashable, Sendable {
    /// The type of the state.
    public let type: ValueType
    /// The value it starts with, and goes back to when it's reset.
    public let initial: Literal
    /// The lowest and highest number it may hold; nil for no bounds.
    public let range: ClosedRange<Double>?
    /// The most characters a string may hold; nil for the standard limit.
    public let maximumLength: Int?
    /// Whether an app's state is kept between runs. Sensitive state never is.
    public let isPersisted: Bool
    /// Whether the state holds personal data: it, and everything computed from it, is never logged, kept or sent
    /// anywhere that doesn't accept sensitive values.
    public let isSensitive: Bool
}
