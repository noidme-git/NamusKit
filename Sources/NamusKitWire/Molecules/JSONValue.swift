import Foundation

/// Any JSON value, for building or reading JSON whose shape isn't a fixed `Codable` type.
///
/// Read JSON with ``init(parsing:)`` when it will be signed, hashed or compared: it refuses any document that two
/// readers could take for different values. Decoding through `JSONDecoder` is the lenient path.
///
/// Numbers are doubles, as in JavaScript and I-JSON (RFC 7493), so integers beyond 2⁵³ lose precision: send
/// identifiers that large as strings (RFC 8785 Appendix D). Reading refuses a 64-bit integer that a double would
/// turn into a different number, unless the text is how JavaScript writes that double, as `1152921504606847000` is
/// for 2⁶⁰. Integers beyond 64 bits are rounded, as in any JSON parser.
///
/// Values compare as Swift compares their parts, so strings and keys that differ only in Unicode normalization are
/// equal, though their canonical bytes differ. Where that matters, as for a signature, compare the bytes
/// ``CanonicalJSONEncoder`` writes.
///
/// ```swift
/// let profile: JSONValue = ["name": "Ada", "languages": ["en", "fr"], "age": 36]
/// let received = try JSONValue(parsing: data)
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

extension JSONValue {
    /// Parses one JSON document strictly, so the value you check is the value every other reader sees.
    ///
    /// RFC 8785 asks this of JSON that will be signed or hashed. Beyond RFC 8259's grammar, parsing refuses what
    /// I-JSON (RFC 7493) rules out, since parsers disagree on it:
    /// - an object that repeats a key, or holds one key in two Unicode normalization forms;
    /// - a string escape that names half of a surrogate pair, and strings that aren't UTF-8;
    /// - a number a double can't carry, as ``JSONValue`` describes;
    /// - a byte order mark, and arrays and objects nested more than 128 deep.
    ///
    /// - Throws: `WireError.truncated` when the bytes end inside the document, `trailingBytes` when more than
    ///   whitespace follows it, `invalidCharacter` or `duplicateKey` with the offset of the problem in `bytes`,
    ///   `invalidUTF8`, `unrepresentableNumber`, or `depthExceedsMaximum`.
    public init(parsing bytes: some DataProtocol) throws(WireError) {
        var parser = JSONParser(bytes)
        self = try parser.parseDocument()
    }
}

extension JSONValue: Codable {
    /// Decodes any JSON value. This is the lenient path: `JSONDecoder` quietly keeps the first of a repeated key,
    /// so read JSON that will be signed, hashed or compared with ``init(parsing:)``.
    ///
    /// Arrays and objects nest at most 128 deep, as ``init(parsing:)`` allows, counted from the top of the document
    /// the decoder reads. Deeper input is refused before it can exhaust the stack.
    ///
    /// - Throws: `WireError.depthExceedsMaximum` for nesting deeper than that. `WireError.unrepresentableNumber` for
    ///   a number JSON can't carry: NaN or an infinity, one too large or too close to zero for a double, or a 64-bit
    ///   integer the double would change (see ``JSONValue``). This path sees a number only as the decoder reads it,
    ///   so it also refuses a fraction above 2⁵³ that the decoder reads as a 64-bit integer, as `JSONDecoder` reads
    ///   `9007199254740993.5`; ``init(parsing:)`` rounds such a fraction to the nearest double. A value that can't
    ///   be read throws the decoder's own error for it, such as a string with a lone surrogate.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try Self.decode(Bool.self, from: container) {
            self = .bool(bool)
        } else if let string = try Self.decode(String.self, from: container) {
            self = .string(string)
        } else if let number = try Self.decodeNumber(from: container) {
            self = .number(number)
        } else {
            // Members decode recursively, one level of the stack for each level of nesting, so refuse to go deeper
            // than the strict path does. The coding path grows by one key at each level.
            guard decoder.codingPath.count < Self.maximumDepth else {
                throw WireError.depthExceedsMaximum(maximum: Self.maximumDepth)
            }
            if (try? decoder.unkeyedContainer()) != nil {
                // Only the kind is tested here: decoding the elements outside `try?` keeps a nested error, such as an
                // unrepresentable number, from turning into a misleading type mismatch.
                self = .array(try container.decode([JSONValue].self))
            } else {
                self = .object(try container.decode([String: JSONValue].self))
            }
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

    /// The value in `container` as `type`, or nil when it's another kind of value. A value of this kind that can't
    /// be read, such as a string with a lone surrogate, throws its own error instead of passing for another kind.
    private static func decode<Value: Decodable>(
        _ type: Value.Type,
        from container: any SingleValueDecodingContainer
    ) throws -> Value? {
        do {
            return try container.decode(type)
        } catch DecodingError.typeMismatch {
            return nil
        }
    }

    /// The number in `container`, or nil when it's another kind of value.
    private static func decodeNumber(from container: any SingleValueDecodingContainer) throws -> Double? {
        let number: Double
        do {
            number = try container.decode(Double.self)
        } catch DecodingError.typeMismatch {
            return nil
        } catch {
            // A number, but one no double comes near, such as 1e400.
            throw WireError.unrepresentableNumber
        }
        // JSON has no NaN or infinities, though decoders of other formats, or of JSON5, may produce them.
        guard number.isFinite else { throw WireError.unrepresentableNumber }
        // From 2⁵³ up every double is a whole number, and the text may be a 64-bit integer it only approximates.
        if number.magnitude >= 0x1p53 {
            if let integer = try? container.decode(Int64.self) {
                guard canRead(integer, as: number) else { throw WireError.unrepresentableNumber }
            } else if let integer = try? container.decode(UInt64.self) {
                guard canRead(integer, as: number) else { throw WireError.unrepresentableNumber }
            }
        }
        return number
    }
}

extension JSONValue {
    /// How deeply arrays and objects may nest in JSON that's read, by either path. Deeper input is refused, so it
    /// can't exhaust the stack while it's read, or later while the value is compared, encoded or freed.
    static let maximumDepth = 128

    /// Whether JSON text naming the whole number `integer` may be read as the double `number`: the double holds it
    /// exactly, or the text is how JavaScript writes that double (RFC 8785 §3.2.2.3), so a double wrote it.
    /// Otherwise a reader of doubles and a reader of 64-bit integers would take the text for different numbers.
    static func canRead(_ integer: some BinaryInteger, as number: Double) -> Bool {
        Double(exactly: integer) != nil || (try? CanonicalJSONEncoder.canonicalNumber(number)) == String(integer)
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
    /// A number. The literal must be one a double holds exactly, as it does every integer within ±2⁵³.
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
