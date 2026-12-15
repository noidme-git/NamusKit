import Foundation
import NamusKitWire

/// What one node of content holds, as ``ContentReader`` reads it: the kinds JSON has, and the moments and lengths of
/// time a value built in Swift holds as they are.
enum ContentShape<Node: ContentNode> {
    /// `null`.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// A number.
    case number(Double)
    /// Text.
    case string(String)
    /// An array's items.
    case array([Node])
    /// An object's members, by name.
    case object([String: Node])
    /// A moment a value holds; JSON writes one as text.
    case date(Date)
    /// A length of time a value holds; JSON writes one as text.
    case duration(Duration)

    /// Whether the node holds others, as an array or an object does: a level of nesting.
    var nests: Bool {
        switch self {
        case .array, .object: true
        case .null, .bool, .number, .string, .date, .duration: false
        }
    }
}

/// Content ``ContentReader`` rebuilds values from: JSON that came from outside the app, or a value the app's Swift
/// built, such as a provider's, read as the JSON content would carry for it. One reader reads both, so a value fits
/// exactly when its JSON would.
protocol ContentNode {
    /// What the node holds.
    var shape: ContentShape<Self> { get }
}

extension JSONValue: ContentNode {
    var shape: ContentShape<JSONValue> {
        switch self {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .array(let items): .array(items)
        case .object(let members): .object(members)
        }
    }
}

extension Value: ContentNode {
    /// The value as the JSON content carries it: a whole number within ±2⁵³ as a number and past it as a string of
    /// digits, a decimal as its digits, money as its `amount` and `currency`, a record as an object and a list as an
    /// array. A moment and a length of time stay as they are, so text takes nothing off their precision.
    var shape: ContentShape<Value> {
        switch self {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .integer(let whole):
            if whole.magnitude <= 1 << 53 { .number(Double(whole)) } else { .string(String(whole)) }
        case .number(let number): .number(number)
        case .decimal(let decimal): .string(decimal.description)
        case .string(let text): .string(text)
        case .date(let date): .date(date)
        case .duration(let duration): .duration(duration)
        case .money(let amount, let currencyCode):
            .object(["amount": .string(amount.description), "currency": .string(currencyCode)])
        case .list(let items): .array(items)
        case .record(let fields): .object(fields)
        }
    }
}
