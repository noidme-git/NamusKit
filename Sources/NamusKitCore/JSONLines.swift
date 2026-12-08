import Foundation

extension Sequence where Element == LogEntry {
    /// The entries as JSON Lines: one JSON object per entry, each on its own line ending in a newline, in the
    /// sequence's order.
    ///
    /// Every object has the same four keys in the same order, so an export reads well as text and parses as JSON:
    ///
    /// ```json
    /// {"date":"2026-12-08T09:30:00.250Z","level":"info","category":"sync","message":"Synced 3 items"}
    /// ```
    ///
    /// Dates are in UTC with milliseconds, and levels are written by name. An empty sequence gives empty data.
    public func jsonLines() -> Data {
        let dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
        var text = ""
        for entry in self {
            text += "{\"date\":"
            JSONText.appendString(dateStyle.format(entry.date), to: &text)
            text += ",\"level\":"
            JSONText.appendString(String(describing: entry.level), to: &text)
            text += ",\"category\":"
            JSONText.appendString(entry.category, to: &text)
            text += ",\"message\":"
            JSONText.appendString(entry.message, to: &text)
            text += "}\n"
        }
        return Data(text.utf8)
    }
}

/// Writes JSON text by hand, so keys keep their order.
enum JSONText {
    /// Appends `string` as a JSON string literal: quoted, with quotes, backslashes and control characters escaped.
    static func appendString(_ string: String, to text: inout String) {
        text.unicodeScalars.append("\"")
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": text += "\\\""
            case "\\": text += "\\\\"
            case "\n": text += "\\n"
            case "\r": text += "\\r"
            case "\t": text += "\\t"
            case "\u{08}": text += "\\b"
            case "\u{0C}": text += "\\f"
            case _ where scalar.value < 0x20:
                text += "\\u00" + String(scalar.value, radix: 16).leftPadded(to: 2)
            default:
                text.unicodeScalars.append(scalar)
            }
        }
        text.unicodeScalars.append("\"")
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        String(repeating: "0", count: Swift.max(0, length - count)) + self
    }
}
