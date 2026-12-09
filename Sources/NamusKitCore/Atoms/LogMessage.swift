import Foundation

/// A log message: literal text, and values interpolated in ways that keep secrets and personal data out of logs.
///
/// Write a message as a string literal. A few kinds of value are written as they are, errors are summarised, and
/// anything else doesn't compile until its author chooses how it's written:
///
/// - Numbers, Booleans, durations and log levels are written as they are: `\(count)`, `\(isOnline)`, `\(elapsed)`.
///   A number can still be personal, such as an account number or a location: write a numeric identifier with
///   `redacted:`, and a location only coarsely, or redacted.
/// - `\(error)` writes only what identifies an error, optional or not: a Swift error's type and case
///   (`StoreError.notFound`), or a Foundation error's domain and code followed by those of the errors beneath it
///   (`NSCocoaErrorDomain 640 ← NSPOSIXErrorDomain 28`), and `nil` for no error. Never its description or payload,
///   which can carry names, paths or message text. An error type can add details that are safe, such as a status
///   code, by conforming to ``LoggableError``.
/// - `\(redacted: id)` writes a short salted hash of `id`, such as `<id:3fa9c1>`, so a log can follow one person,
///   device or conversation without revealing who or what it is. The ``Log`` writing the message supplies the
///   ``Redactor``; without one, the identifier is written as `<redacted>`.
/// - `\(public: value)` writes a value's description as it is. Use it only for text checked to be free of secrets
///   and personal data, such as the name of a state or a setting.
///
/// ```swift
/// log.info("Sent \(count) messages to \(redacted: contactID) in \(elapsed)")
/// log.error("Couldn't save the draft: \(error)")
/// log.notice("Switched to the \(public: route.name) route")
/// ```
///
/// Strings, URLs, dates, results and other values have no plain interpolation: a URL can carry a name or a token,
/// and a result its payload. Write them with `public:` or `redacted:`, or log only the parts that are safe.
public struct LogMessage: Sendable, ExpressibleByStringInterpolation {
    /// A piece of a message: text written as is, or an identifier written as its token.
    enum Segment: Sendable, Equatable {
        case text(String)
        case identifier(Data)
    }

    var segments: [Segment]

    /// Creates a message from a string literal.
    public init(stringLiteral value: String) {
        segments = [.text(value)]
    }

    /// Creates a message from a string literal with interpolated values.
    public init(stringInterpolation: StringInterpolation) {
        segments = stringInterpolation.segments
    }

    /// The message as a sink receives it, with each identifier turned into its token.
    func rendered(with redactor: Redactor?) -> String {
        var text = ""
        for segment in segments {
            switch segment {
            case .text(let piece):
                text += piece
            case .identifier(let bytes):
                text += redactor?.redact(bytes) ?? Redactor.hiddenToken
            }
        }
        return text
    }

    /// Builds a message from a string literal's text and interpolated values. The compiler uses it; write string
    /// literals instead of calling it.
    public struct StringInterpolation: StringInterpolationProtocol, Sendable {
        var segments: [Segment] = []

        /// Creates an empty interpolation with room for the literal's pieces.
        public init(literalCapacity: Int, interpolationCount: Int) {
            segments.reserveCapacity(2 * interpolationCount + 1)
        }

        /// Appends a piece of the literal's text.
        public mutating func appendLiteral(_ literal: String) {
            appendText(literal)
        }

        /// Appends an integer, such as a count or a status code.
        public mutating func appendInterpolation(_ value: some BinaryInteger) {
            appendText(String(value))
        }

        /// Appends a floating-point number, such as a ratio or a time in seconds.
        public mutating func appendInterpolation(_ value: some BinaryFloatingPoint) {
            appendText(String(describing: value))
        }

        /// Appends `true` or `false`.
        public mutating func appendInterpolation(_ value: Bool) {
            appendText(String(describing: value))
        }

        /// Appends a duration, such as `1.5 seconds`.
        public mutating func appendInterpolation(_ value: Duration) {
            appendText(String(describing: value))
        }

        /// Appends a level's name, such as `warning`.
        public mutating func appendInterpolation(_ value: LogLevel) {
            appendText(String(describing: value))
        }

        /// Appends what identifies an error, never its description: a ``LoggableError``'s own summary, a Swift error's
        /// type and case, or a Foundation error's domain and code, each followed by the domains and codes of the
        /// errors beneath it; `nil` when there's no error.
        public mutating func appendInterpolation(_ error: (any Error)?) {
            appendText(error.map(ErrorSummary.text(for:)) ?? "nil")
        }

        /// Appends a value's description as it is. Use it only for text checked to be free of secrets and personal
        /// data, such as the name of a state or a setting.
        public mutating func appendInterpolation(public value: some CustomStringConvertible) {
            appendText(value.description)
        }

        /// Appends a short salted hash of an identifier, such as `<id:3fa9c1>`, made from its description.
        public mutating func appendInterpolation(redacted identifier: some CustomStringConvertible) {
            segments.append(.identifier(Redactor.bytes(of: identifier.description)))
        }

        /// Appends a short salted hash of an identifier's bytes, such as a raw key.
        public mutating func appendInterpolation(redacted identifier: Data) {
            segments.append(.identifier(identifier))
        }

        private mutating func appendText(_ text: String) {
            if case .text(let previous)? = segments.last {
                segments[segments.count - 1] = .text(previous + text)
            } else {
                segments.append(.text(text))
            }
        }
    }
}

/// What identifies an error, without the description or payload that can carry personal data.
enum ErrorSummary {
    /// How many errors deep a summary follows the chain of underlying errors.
    static let maximumDepth = 4

    /// "StoreError.notFound", "NSCocoaErrorDomain 640 ← NSPOSIXErrorDomain 28", or a ``LoggableError``'s own summary.
    static func text(for error: any Error) -> String {
        let nsError = error as NSError
        var parts: [String]
        if let error = error as? any LoggableError {
            parts = [error.logDescription]
        } else if nsError.domain == String(reflecting: type(of: error)) {
            // A Swift error that doesn't name its own domain bridges with its type's name as the domain, and a code
            // that doesn't follow the order its cases were written in: its type and case say more.
            parts = [name(of: error)]
        } else {
            parts = ["\(nsError.domain) \(nsError.code)"]
        }
        var underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        while let next = underlying, parts.count < maximumDepth {
            parts.append("\(next.domain) \(next.code)")
            underlying = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return parts.joined(separator: " ← ")
    }

    /// "StoreError.notFound" for an enum's case, "Parser.Failure" for any other type: never the payload.
    static func name(of error: any Error) -> String {
        let errorType = type(of: error)
        let typeName = Self.typeName(of: errorType)
        let mirror = Mirror(reflecting: error)
        guard mirror.displayStyle == .enum else { return typeName }
        // A case with a payload reflects as one child named after the case; the payload itself is left out.
        if let caseName = mirror.children.first?.label {
            return "\(typeName).\(caseName)"
        }
        // A case without a payload describes itself by its name, unless its type describes itself another way, which
        // could say anything. The type is asked, not the value: any error passes as an `NSError`, which describes
        // itself.
        let describesItself = errorType is any CustomStringConvertible.Type
            || errorType is any CustomDebugStringConvertible.Type
            || errorType is any TextOutputStreamable.Type
        return describesItself ? typeName : "\(typeName).\(String(describing: error))"
    }

    /// A type's name with the types it's nested in, without its module: "Outer.InnerError". Its own name alone when
    /// the full one has parts that aren't names, as a private type's or a function's local type's does.
    static func typeName(of type: Any.Type) -> String {
        let fullName = String(reflecting: type)
        guard !fullName.contains("("), let moduleEnd = fullName.firstIndex(of: ".") else {
            return String(describing: type)
        }
        return String(fullName[fullName.index(after: moduleEnd)...])
    }
}
