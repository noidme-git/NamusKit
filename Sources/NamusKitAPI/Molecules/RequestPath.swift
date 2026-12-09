/// The path of a request under the client's base URL: literal text gives its structure, and every value interpolated
/// into it stays inside its segment.
///
/// Write a path as a string literal, and interpolate the values it carries:
///
/// ```swift
/// Endpoint(path: "files/\(name)")                     // "report/2026.pdf" goes as files/report%2F2026.pdf
/// Endpoint(path: "folders/\(folder)/\(subpath: file)") // "docs/a b.md" goes as folders/…/docs/a%20b.md
/// ```
///
/// The client percent-encodes the path as it builds the request:
///
/// - Literal text is the structure: its slashes separate segments, and the characters a path segment allows stay as
///   written (ASCII letters and digits, `-._~`, `!$&'()*+,;=`, `:` and `@`). Anything else, such as a space, `?`,
///   `#` or `%`, is percent-encoded, so it stays text.
/// - An interpolated value is data: only ASCII letters and digits and `-._~` stay, and everything else, `/`, `;`
///   and `+` included, is percent-encoded. A value can't add a segment or a parameter, and every server reads it as
///   the same plain text.
/// - A value interpolated with `subpath:` is a path of its own, such as a file's place in a folder: its slashes
///   separate segments, and each segment is encoded as a value.
/// - A path interpolated into another goes in as it is, structure included.
///
/// A path never leaves the base URL's path, and a value never goes missing from it: a path with a `.` or `..`
/// segment, or with an empty interpolated value, fails with ``APIError/invalidURL`` before anything is sent. A
/// leading slash still means "under the base URL".
public struct RequestPath: Sendable, Hashable, CustomStringConvertible, ExpressibleByStringInterpolation {
    /// The path percent-encoded, as it goes under the base URL.
    let percentEncoded: String

    /// Whether the path names what its text says: it has no `.` or `..` segment, and no interpolated value was empty.
    let isValid: Bool

    /// Creates a path from literal text, all of it structure.
    ///
    /// - Parameter text: The path, such as `"profiles/me"`.
    public init(stringLiteral text: String) {
        var path = StringInterpolation(literalCapacity: text.utf8.count, interpolationCount: 0)
        path.appendLiteral(text)
        self.init(stringInterpolation: path)
    }

    /// Creates a path from literal text and the values interpolated into it.
    ///
    /// - Parameter stringInterpolation: The path as the string literal built it.
    public init(stringInterpolation: StringInterpolation) {
        percentEncoded = stringInterpolation.percentEncoded
        let segments = percentEncoded.split(separator: "/", omittingEmptySubsequences: false)
        isValid = !stringInterpolation.hasInvalidValue && !segments.contains { $0 == "." || $0 == ".." }
    }

    /// The path percent-encoded, as it goes under the base URL, such as `files/report%2F2026.pdf`.
    public var description: String {
        percentEncoded
    }

    /// Builds a ``RequestPath`` from a string literal: the literal text gives the structure, and interpolated values
    /// stay inside their segments.
    public struct StringInterpolation: StringInterpolationProtocol {
        /// The path so far, percent-encoded.
        var percentEncoded = ""

        /// Whether a value interpolated so far can't be part of a path: it was empty, or an invalid path itself.
        var hasInvalidValue = false

        /// Creates an empty path to build on.
        ///
        /// - Parameters:
        ///   - literalCapacity: About how many characters of literal text the path has.
        ///   - interpolationCount: How many values are interpolated into it.
        public init(literalCapacity: Int, interpolationCount: Int) {
            percentEncoded.reserveCapacity(literalCapacity + 16 * interpolationCount)
        }

        /// Appends literal text, whose slashes separate segments.
        ///
        /// - Parameter literal: Text written in the string literal.
        public mutating func appendLiteral(_ literal: String) {
            percentEncoded += PercentEncoding.pathLiteral(literal)
        }

        /// Appends a value as text inside the current segment, a slash in it included.
        ///
        /// - Parameter value: The value, written as its `description`, which mustn't be empty.
        public mutating func appendInterpolation(_ value: some CustomStringConvertible) {
            let text = value.description
            hasInvalidValue = hasInvalidValue || text.isEmpty
            percentEncoded += PercentEncoding.pathValue(text)
        }

        /// Appends a path of several segments, such as a file's place in a folder: its slashes separate segments,
        /// and each segment is encoded as a value.
        ///
        /// - Parameter subpath: The path, such as `"docs/guide.md"`, which mustn't be empty, or have a `.` or `..`
        ///   segment.
        public mutating func appendInterpolation(subpath: some StringProtocol) {
            hasInvalidValue = hasInvalidValue || subpath.isEmpty
            percentEncoded += subpath
                .split(separator: "/", omittingEmptySubsequences: false)
                .map { PercentEncoding.pathValue($0) }
                .joined(separator: "/")
        }

        /// Appends another path as it is, its structure included.
        ///
        /// - Parameter path: The path to append, such as a prefix several endpoints share.
        public mutating func appendInterpolation(_ path: RequestPath) {
            hasInvalidValue = hasInvalidValue || !path.isValid
            percentEncoded += path.percentEncoded
        }
    }
}
