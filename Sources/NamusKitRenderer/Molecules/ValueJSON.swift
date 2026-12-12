import Foundation
import NamusKitLanguage
import NamusKitWire

/// Values written as JSON: for the app state kept between runs, and for the bodies of requests to the app's backends.
///
/// Numbers and flags are JSON's own; a whole number past ±2⁵³, which no JSON number carries exactly and state never
/// holds, has no JSON form. Decimals are text, so no digit is lost, and moments are RFC 3339 text. Money is an object
/// of its amount, as text, and its currency, and a record is an object of its fields. A length of time is written
/// as its form says: seconds, as a number, where the renderer reads it back itself, or the ISO 8601 text content uses
/// (`P2D`, `PT90S`) where a backend reads it.
///
/// It's pure: what calls it logs what it decides.
enum ValueJSON {
    /// How a length of time is written.
    enum DurationForm {
        /// Its seconds, as a number.
        case seconds
        /// ISO 8601 text, in the subset content is read in: whole days, or whole seconds.
        case text
    }

    /// The JSON form of `value`; nil for a number that isn't finite, a whole number past ±2⁵³, a length of time with
    /// no form, or a list or record holding one.
    static func json(of value: Value, durations form: DurationForm) -> JSONValue? {
        switch value {
        case .null: return .null
        case .bool(let flag): return .bool(flag)
        case .integer(let whole):
            return whole.magnitude <= ValueCoercion.exactWholeNumbers ? .number(Double(whole)) : nil
        case .number(let number): return number.isFinite ? .number(number) : nil
        case .decimal(let decimal): return .string(decimal.description)
        case .string(let text): return .string(text)
        case .date(let date): return .string(date.formatted(.iso8601))
        case .duration(let duration): return json(of: duration, form: form)
        case .money(let amount, let code):
            return .object(["amount": .string(amount.description), "currency": .string(code)])
        case .list(let items):
            var written: [JSONValue] = []
            for item in items {
                guard let json = json(of: item, durations: form) else { return nil }
                written.append(json)
            }
            return .array(written)
        case .record(let fields):
            var written: [String: JSONValue] = [:]
            for (name, field) in fields {
                guard let json = json(of: field, durations: form) else { return nil }
                written[name] = json
            }
            return .object(written)
        }
    }

    /// The most days, and the most seconds, the content form of a length of time writes.
    private static let mostDays: Int64 = 9_999
    private static let mostSeconds: Int64 = 999_999

    private static func json(of duration: Duration, form: DurationForm) -> JSONValue? {
        let (seconds, attoseconds) = duration.components
        switch form {
        case .seconds:
            return .number(Double(seconds) + Double(attoseconds) / 1e18)
        case .text:
            guard attoseconds == 0, seconds >= 0 else { return nil }
            if seconds > 0, seconds.isMultiple(of: 86_400), seconds / 86_400 <= mostDays {
                return .string("P\(seconds / 86_400)D")
            }
            return seconds <= mostSeconds ? .string("PT\(seconds)S") : nil
        }
    }
}
