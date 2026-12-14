import Foundation

/// Reads the dates content and formulas write: RFC 3339 with an offset (`2026-12-11T09:30:00Z`,
/// `2026-12-11T15:00:00+05:30`), with or without fractional seconds, naming one of the ``moments``. Text without an
/// offset names no moment, so it's refused.
enum DateText {
    /// The moments a date's text may name: from the first moment of the year 0000 to the last of 9999, in UTC, the
    /// years RFC 3339 writes in four digits. A longer year, or an offset that carries a moment past either end, names
    /// none. ISO 8601 text is read in the Gregorian calendar Foundation keeps, which follows the Julian one before
    /// 1582, so the year 0000 starts 62,167,392,000 seconds before 1970.
    static let moments = Date(timeIntervalSince1970: -62_167_392_000)..<Date(timeIntervalSince1970: 253_402_300_800)

    /// The moment `text` names, or nil for any other text.
    static func date(from text: String) -> Date? {
        guard text.utf8.count <= 40, hasOffset(text) else { return nil }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let date = (try? Date(text, strategy: .iso8601)) ?? (try? fractional.parse(text)) else { return nil }
        return moments.contains(date) ? date : nil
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
