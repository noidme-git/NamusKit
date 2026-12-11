/// The name a module is known by, such as "payments" or "catalog".
///
/// Other modules name it in their ``ModuleDependency`` values, the app names it among its required modules, and the
/// logs write it as it is, so it must be a constant written in code: never a person's name, an account or anything a
/// person typed.
///
/// ```swift
/// extension ModuleID {
///     static let payments: ModuleID = "payments"
/// }
/// ```
public struct ModuleID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    /// The name, as written in code.
    public let rawValue: String

    /// Creates an identifier from a name written in code.
    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// Creates an identifier from a string literal.
    public init(stringLiteral value: String) {
        self.init(value)
    }

    /// The name, as written in code.
    public var description: String {
        rawValue
    }
}
