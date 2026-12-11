/// A constant written in a definition: `true`, `42`, `"prominent"`, a list of these, or `null` for an optional.
///
/// A literal is never read as anything else: a string literal is a string, not a formula, a key or a path, whatever
/// it holds. Strings are at most 4,096 characters and lists at most 64 elements.
public indirect enum Literal: Hashable, Sendable {
    /// `null`: no value, for an optional.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// A number, as JSON carries it.
    case number(Double)
    /// A string.
    case string(String)
    /// A list of literals.
    case list([Literal])
}
