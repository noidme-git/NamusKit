import Foundation

/// Encodes values as canonical JSON (RFC 8785, the JSON Canonicalization Scheme): the same value always gives the
/// same bytes, on any platform and in any language that implements the RFC, so the bytes can be signed and hashed.
///
/// Object keys are sorted by their UTF-16 code units, there's no whitespace, strings escape only what JSON
/// requires (quote, backslash and control characters, in their shortest form), and numbers are written the way
/// JavaScript writes doubles.
///
/// ```swift
/// let bytes = try CanonicalJSONEncoder().encode(request)
/// let signature = try key.signature(for: bytes)
/// ```
///
/// To check a signature over JSON you received, parse it strictly, canonicalize what you parsed, and from then on
/// use only that value, never the received bytes:
///
/// ```swift
/// let value = try JSONValue(parsing: received)
/// let canonical = try CanonicalJSONEncoder().encode(value)
/// guard key.isValidSignature(signature, for: canonical) else { throw … }
/// ```
public struct CanonicalJSONEncoder: Sendable {
    private let encoder: JSONEncoder

    /// Creates a canonical encoder. `encoder` turns `Encodable` values into JSON first, so its date, data and key
    /// strategies apply; its output formatting doesn't matter.
    ///
    /// Configure `encoder` before passing it in, and don't change it afterwards. It's a class, so this encoder and
    /// every copy of it share it: a later change, made from any thread, would change the bytes they write.
    public init(encoder: JSONEncoder = JSONEncoder()) {
        self.encoder = encoder
    }

    /// The canonical bytes of `value`.
    ///
    /// - Throws: `WireError.unrepresentableNumber` for a number that isn't finite.
    public func encode(_ value: JSONValue) throws(WireError) -> Data {
        var output: [UInt8] = []
        try Self.write(value, to: &output)
        return Data(output)
    }

    /// The canonical bytes of `value`, which `encoder` writes as JSON and ``JSONValue/init(parsing:)`` reads back.
    ///
    /// - Throws: Whatever `JSONEncoder` or `value`'s own `encode(to:)` throws; `WireError.unrepresentableNumber` for
    ///   a number a double can't carry, such as an `Int64` beyond 2⁵³ that no double holds; and
    ///   `depthExceedsMaximum` for a value nested more deeply than ``JSONValue/init(parsing:)`` reads.
    public func encode(_ value: some Encodable) throws -> Data {
        try encode(JSONValue(parsing: encoder.encode(value)))
    }

    private static func write(_ value: JSONValue, to output: inout [UInt8]) throws(WireError) {
        switch value {
        case .null:
            output += "null".utf8
        case .bool(let bool):
            output += (bool ? "true" : "false").utf8
        case .number(let number):
            output += try canonicalNumber(number).utf8
        case .string(let string):
            write(string, to: &output)
        case .array(let array):
            output.append(UInt8(ascii: "["))
            for (position, element) in array.enumerated() {
                if position > 0 { output.append(UInt8(ascii: ",")) }
                try write(element, to: &output)
            }
            output.append(UInt8(ascii: "]"))
        case .object(let object):
            output.append(UInt8(ascii: "{"))
            let members = object.sorted { $0.key.utf16.lexicographicallyPrecedes($1.key.utf16) }
            for (position, member) in members.enumerated() {
                if position > 0 { output.append(UInt8(ascii: ",")) }
                write(member.key, to: &output)
                output.append(UInt8(ascii: ":"))
                try write(member.value, to: &output)
            }
            output.append(UInt8(ascii: "}"))
        }
    }

    /// A JSON string literal. Quote, backslash and the C0 controls are ASCII, so they never occur inside a
    /// multi-byte UTF-8 sequence and the bytes can be escaped one by one.
    private static func write(_ string: String, to output: inout [UInt8]) {
        output.append(UInt8(ascii: "\""))
        for byte in string.utf8 {
            switch byte {
            case UInt8(ascii: "\""): output += #"\""#.utf8
            case UInt8(ascii: "\\"): output += #"\\"#.utf8
            case 0x08: output += #"\b"#.utf8
            case 0x09: output += #"\t"#.utf8
            case 0x0A: output += #"\n"#.utf8
            case 0x0C: output += #"\f"#.utf8
            case 0x0D: output += #"\r"#.utf8
            case 0x00..<0x20:
                output += #"\u00"#.utf8
                output += Hex.encode([byte]).utf8
            default: output.append(byte)
            }
        }
        output.append(UInt8(ascii: "\""))
    }

    /// `number` as ECMAScript's Number.prototype.toString writes it (RFC 8785 §3.2.2.3). Swift's `description`
    /// already gives the shortest digits that round-trip, choosing the closest (and on a tie the even) candidate,
    /// as ECMAScript does; only the layout differs.
    static func canonicalNumber(_ number: Double) throws(WireError) -> String {
        guard number.isFinite else { throw .unrepresentableNumber }
        if number == 0 { return "0" }
        if number < 0 { return "-" + (try canonicalNumber(-number)) }

        // Split `description` ("123.45", "1e-07", "1.5e+300") into significant digits and the decimal exponent
        // `point`, with number = 0.digits × 10^point.
        let text = number.description
        let parts = text.split(separator: "e", maxSplits: 1)
        let mantissa = parts[0]
        let exponent = parts.count > 1 ? Int(parts[1])! : 0
        let integerDigits = mantissa.prefix { $0 != "." }
        let fractionDigits = mantissa.dropFirst(integerDigits.count + 1)
        var digits = Array(integerDigits + fractionDigits)
        var point = integerDigits.count + exponent
        while digits.first == "0" {
            digits.removeFirst()
            point -= 1
        }
        while digits.last == "0" {
            digits.removeLast()
        }

        let count = digits.count
        if count <= point, point <= 21 {
            return String(digits) + String(repeating: "0", count: point - count)
        }
        if 0 < point, point <= 21 {
            return String(digits[..<point]) + "." + String(digits[point...])
        }
        if -6 < point, point <= 0 {
            return "0." + String(repeating: "0", count: -point) + String(digits)
        }
        let power = point - 1
        let sign = power < 0 ? "-" : "+"
        let lead = count == 1 ? String(digits) : String(digits[0]) + "." + String(digits[1...])
        return lead + "e" + sign + String(power.magnitude)
    }
}
