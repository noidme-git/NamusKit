import Foundation

/// Reads the dates content and formulas write: RFC 3339 with an offset (`2026-12-11T09:30:00Z`,
/// `2026-12-11T15:00:00+05:30`), with or without fractional seconds. Text without an offset names no moment, so it's
/// refused.
enum DateText {
    /// The moment `text` names, or nil for any other text.
    static func date(from text: String) -> Date? {
        guard text.utf8.count <= 40, hasOffset(text) else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return try? fractional.parse(text)
    }

    /// Whether the text ends in `Z` or a `±hh:mm` offset after a time.
    private static func hasOffset(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.contains(UInt8(ascii: "T")) else { return false }
        if bytes.last == UInt8(ascii: "Z") { return true }
        guard bytes.count >= 6 else { return false }
        let sign = bytes[bytes.count - 6]
        return (sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-")) && bytes[bytes.count - 3] == UInt8(ascii: ":")
    }
}
