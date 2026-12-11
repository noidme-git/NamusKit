import Foundation

/// The rules a route's parameter follows: what kind of value it holds, its limits, and whether a link may leave it
/// out.
///
/// A link is untrusted input, so each parameter says exactly what it accepts and anything else is refused before a
/// handler sees it. A value is never empty, and never holds a control character, a line break or an invisible
/// formatting character such as a right-to-left override.
///
/// ```swift
/// RoutePattern("product", path: "products/{id}", parameters: [
///     "id": .integer(in: 1...),
///     "colour": .choice(["red", "blue"]).optional,
/// ])
/// ```
public struct RouteParameter: Sendable, Hashable {
    /// What a parameter holds.
    enum Kind: Sendable, Hashable {
        case integer(ClosedRange<Int>)
        case token(maximumLength: Int)
        case text(maximumLength: Int)
        case uuid
        case choice(Set<String>)
        case boolean
    }

    let kind: Kind
    /// Whether a link may leave the parameter out. Only query parameters may be optional.
    public let isOptional: Bool

    private init(_ kind: Kind, isOptional: Bool = false) {
        self.kind = kind
        self.isOptional = isOptional
    }

    /// A whole number in `range`, written in decimal digits with an optional leading minus and no leading zeros.
    public static func integer(in range: ClosedRange<Int> = Int.min...Int.max) -> RouteParameter {
        RouteParameter(.integer(range))
    }

    /// A whole number of at least `lowerBound`, such as `.integer(in: 1...)`.
    public static func integer(in range: PartialRangeFrom<Int>) -> RouteParameter {
        integer(in: range.lowerBound...Int.max)
    }

    /// An identifier made of ASCII letters, digits, hyphens and underscores, such as a slug, of at most
    /// `maximumLength` characters.
    public static func token(maximumLength: Int = 64) -> RouteParameter {
        RouteParameter(.token(maximumLength: max(1, maximumLength)))
    }

    /// Free text of at most `maximumLength` characters, such as a search term.
    public static func text(maximumLength: Int = 256) -> RouteParameter {
        RouteParameter(.text(maximumLength: max(1, maximumLength)))
    }

    /// A UUID in its usual form of 36 characters, in either case.
    public static let uuid = RouteParameter(.uuid)

    /// One of `values`, exactly as written.
    public static func choice(_ values: Set<String>) -> RouteParameter {
        RouteParameter(.choice(values))
    }

    /// `true` or `false`, also written `1` or `0`.
    public static let boolean = RouteParameter(.boolean)

    /// The same rules, for a query parameter a link may leave out.
    public var optional: RouteParameter {
        RouteParameter(kind, isOptional: true)
    }

    /// The typed value `text` holds under these rules, or nil when the rules refuse it.
    func value(from text: String) -> RouteValue? {
        guard !text.isEmpty, !text.unicodeScalars.contains(where: Self.isRefused) else { return nil }
        switch kind {
        case .integer(let range):
            guard let number = Self.integer(from: text), range.contains(number) else { return nil }
            return .integer(number)
        case .token(let maximumLength):
            guard text.count <= maximumLength, text.unicodeScalars.allSatisfy(Self.isTokenScalar) else { return nil }
            return .text(text)
        case .text(let maximumLength):
            guard text.count <= maximumLength else { return nil }
            return .text(text)
        case .uuid:
            guard text.utf8.count == 36, let uuid = UUID(uuidString: text) else { return nil }
            return .uuid(uuid)
        case .choice(let values):
            return values.contains(text) ? .text(text) : nil
        case .boolean:
            switch text {
            case "true", "1": return .boolean(true)
            case "false", "0": return .boolean(false)
            default: return nil
            }
        }
    }

    /// A decimal integer with an optional leading minus and no leading zeros, or nil. `-0` is refused, so one number
    /// has one spelling.
    private static func integer(from text: String) -> Int? {
        let digits = text.hasPrefix("-") ? text.dropFirst() : Substring(text)
        guard
            !digits.isEmpty,
            digits.utf8.count <= 19,
            digits.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }),
            digits == "0" || !digits.hasPrefix("0"),
            text != "-0"
        else { return nil }
        return Int(text)
    }

    private static func isTokenScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || scalar == "-" || scalar == "_")
    }

    /// Control characters, invisible formatting characters such as bidirectional overrides, and line and paragraph
    /// separators.
    private static func isRefused(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: true
        default: false
        }
    }
}
