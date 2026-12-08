import Foundation

/// Any JSON value, for building or reading JSON whose shape isn't a fixed `Codable` type.
///
/// Numbers are doubles, as in JavaScript and I-JSON (RFC 7493). Decoding refuses an integer a double can't hold
/// exactly rather than rounding it, so a 64-bit identifier never changes silently; send such numbers as strings.
///
/// ```swift
/// let event: JSONValue = ["kind": 1, "tags": [["p", "…"]], "content": "Hello"]
/// let value = try JSONDecoder().decode(JSONValue.self, from: data)
/// ```
public enum JSONValue: Sendable, Hashable {
    /// `null`.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// A number.
    case number(Double)
    /// A string.
    case string(String)
    /// An array.
    case array([JSONValue])
    /// An object. Keys are unique, as I-JSON requires.
    case object([String: JSONValue])
}

extension JSONValue: Codable {
    /// Decodes any JSON value.
    ///
    /// - Throws: `WireError.unrepresentableNumber` for an integer beyond ±2⁵³ that a double can't hold exactly.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let number = try? container.decode(Double.self) {
            if number.magnitude >= 0x1p53, number.rounded() == number {
                if let integer = try? container.decode(Int64.self), Double(exactly: integer) == nil {
                    throw WireError.unrepresentableNumber
                }
                if let integer = try? container.decode(UInt64.self), Double(exactly: integer) == nil {
                    throw WireError.unrepresentableNumber
                }
            }
            self = .number(number)
        } else if (try? decoder.unkeyedContainer()) != nil {
            // Only the kind is tested here: decoding the elements outside `try?` keeps a nested error, such as an
            // unrepresentable number, from turning into a misleading type mismatch.
            self = .array(try container.decode([JSONValue].self))
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    /// Encodes the value as the JSON it stands for.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let bool): try container.encode(bool)
        case .number(let number): try container.encode(number)
        case .string(let string): try container.encode(string)
        case .array(let array): try container.encode(array)
        case .object(let object): try container.encode(object)
        }
    }
}

extension JSONValue: ExpressibleByNilLiteral {
    /// `null`.
    public init(nilLiteral: ()) { self = .null }
}

extension JSONValue: ExpressibleByBooleanLiteral {
    /// A boolean.
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension JSONValue: ExpressibleByIntegerLiteral {
    /// A number. The literal must be one a double holds exactly (within ±2⁵³).
    public init(integerLiteral value: Int) {
        guard let number = Double(exactly: value) else {
            preconditionFailure("\(value) isn't exactly representable as a JSON number; use a string")
        }
        self = .number(number)
    }
}

extension JSONValue: ExpressibleByFloatLiteral {
    /// A number.
    public init(floatLiteral value: Double) { self = .number(value) }
}

extension JSONValue: ExpressibleByStringLiteral {
    /// A string.
    public init(stringLiteral value: String) { self = .string(value) }
}

extension JSONValue: ExpressibleByArrayLiteral {
    /// An array.
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}

extension JSONValue: ExpressibleByDictionaryLiteral {
    /// An object. Repeating a key is a programming error, as in a `Dictionary` literal.
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
}
