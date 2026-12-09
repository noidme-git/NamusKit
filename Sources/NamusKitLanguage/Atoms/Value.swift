import Foundation

/// A value at run time: what a formula reads from state, parameters, content and settings, and what it computes.
///
/// Values are plain data. A ``ValueType`` says how one is read: an `id`, an enumeration's case and a delivery status
/// are strings; a record, an image, a stock status, a rating summary and a presence are records of their fields.
public indirect enum Value: Hashable, Sendable {
    /// No value.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// A whole number.
    case integer(Int)
    /// A double.
    case number(Double)
    /// An exact decimal.
    case decimal(Decimal)
    /// Text: content, an identifier, or an enumeration's case.
    case string(String)
    /// A moment.
    case date(Date)
    /// A length of time.
    case duration(Duration)
    /// An amount of money and its ISO 4217 currency code.
    case price(amount: Decimal, currencyCode: String)
    /// A list.
    case list([Value])
    /// A record's fields by name.
    case record([String: Value])

    /// The member `name` of a record, or nil when this isn't a record or has no such field.
    public subscript(member name: String) -> Value? {
        if case .record(let fields) = self { return fields[name] }
        return nil
    }
}
