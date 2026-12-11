import Foundation

/// Puts parameter values into URLs, the one way every renderer does: each value is text percent-encoded with nothing
/// left but RFC 3986's unreserved characters, a path segment is never empty, `.` or `..`, and the URL that results
/// must stay under the base it was built on.
enum URLComposer {
    /// The text of a value that can go into a URL: text, an identifier or an enumeration's case as it is, a number,
    /// `true` or `false`, a date in RFC 3339, a duration in seconds as ISO 8601's `PTnS`; nil for any other value.
    static func text(of value: Value) -> String? {
        switch value {
        case .string(let text): text
        case .integer(let integer): String(integer)
        case .number(let number) where number.isFinite: String(number)
        case .decimal(let decimal) where !decimal.isNaN: decimal.description
        case .bool(let flag): flag ? "true" : "false"
        case .date(let date): date.formatted(.iso8601)
        case .duration(let duration): "PT\(duration.components.seconds)S"
        default: nil
        }
    }

    /// `text` with every byte but the unreserved characters (`A`–`Z`, `a`–`z`, `0`–`9`, `-`, `.`, `_`, `~`)
    /// percent-encoded, so `/`, `?`, `#`, `%` and the rest can't change the URL's shape.
    static func encoded(_ text: String) -> String {
        var result = ""
        for byte in text.utf8 {
            if isUnreserved(byte) {
                result.unicodeScalars.append(Unicode.Scalar(byte))
            } else {
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    /// One path segment holding `value`, encoded; it's refused when it's empty, `.` or `..`, which would name no
    /// segment or walk out of the path.
    static func segment(_ value: Value) throws(LanguageError.URLFailure) -> String {
        guard let text = text(of: value) else { throw .notScalar }
        guard !text.isEmpty, text != ".", text != ".." else { throw .dotSegment }
        return encoded(text)
    }

    /// The URL `text` gives, once it keeps `base`'s scheme, host and port and its path starts with `base`'s.
    static func url(_ text: String, within base: URL) throws(LanguageError.URLFailure) -> URL {
        guard let url = URL(string: text), url.scheme == base.scheme, url.host() == base.host(),
              url.port == base.port, url.user() == nil, url.fragment() == nil,
              url.path(percentEncoded: true).hasPrefix(base.path(percentEncoded: true)) else {
            throw .outsideBase
        }
        return url
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        ASCII.isLetter(byte) || ASCII.isDigit(byte) || [UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"),
            UInt8(ascii: "~")].contains(byte)
    }
}
