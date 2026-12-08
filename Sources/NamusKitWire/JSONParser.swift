import Foundation

/// Reads JSON text strictly: RFC 8259's grammar, refusing whatever I-JSON (RFC 7493) rules out as RFC 8785 §3.1
/// applies it, so a document parses only when every conforming reader takes it for the same value.
struct JSONParser {
    /// How deeply arrays and objects may nest. Deeper input is refused, so it can't exhaust the stack here or later,
    /// when the value is compared, encoded or freed.
    static let maximumDepth = 128

    /// Where exponents are clamped while reading. Past it a number is infinite or zero as a double unless it has
    /// over a trillion digits, so the clamp never changes what's refused.
    private static let exponentLimit = 1 << 40

    private let bytes: [UInt8]
    private var position = 0

    init(_ bytes: some DataProtocol) {
        self.bytes = Array(bytes)
    }

    /// The one value the bytes hold, with nothing but whitespace around it.
    mutating func parseDocument() throws(WireError) -> JSONValue {
        let value = try parseValue(depth: 0)
        skipWhitespace()
        guard position == bytes.count else { throw .trailingBytes(count: bytes.count - position) }
        return value
    }

    /// A value inside `depth` arrays and objects.
    private mutating func parseValue(depth: Int) throws(WireError) -> JSONValue {
        skipWhitespace()
        guard let byte = currentByte else { throw .truncated }
        switch byte {
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            guard depth < Self.maximumDepth else { throw .depthExceedsMaximum(maximum: Self.maximumDepth) }
            if byte == UInt8(ascii: "{") {
                return try parseObject(depth: depth + 1)
            }
            return try parseArray(depth: depth + 1)
        case UInt8(ascii: "\""):
            return .string(try parseString())
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
            return .number(try parseNumber())
        case UInt8(ascii: "t"):
            try expectLiteral("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expectLiteral("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expectLiteral("null")
            return .null
        default:
            throw .invalidCharacter(offset: position)
        }
    }

    /// An object, from its opening brace. Its values sit inside `depth` arrays and objects.
    private mutating func parseObject(depth: Int) throws(WireError) -> JSONValue {
        position += 1
        var members: [String: JSONValue] = [:]
        skipWhitespace()
        if currentByte == UInt8(ascii: "}") {
            position += 1
            return .object(members)
        }
        repeat {
            skipWhitespace()
            let keyOffset = position
            let key = try parseString()
            // Swift compares strings by canonical equivalence, so this also refuses one key spelled in two Unicode
            // normalization forms, which a dictionary couldn't keep apart.
            guard members[key] == nil else { throw .duplicateKey(offset: keyOffset) }
            skipWhitespace()
            try expect(UInt8(ascii: ":"))
            members[key] = try parseValue(depth: depth)
        } while try parseSeparator(closing: UInt8(ascii: "}"))
        return .object(members)
    }

    /// An array, from its opening bracket. Its elements sit inside `depth` arrays and objects.
    private mutating func parseArray(depth: Int) throws(WireError) -> JSONValue {
        position += 1
        var elements: [JSONValue] = []
        skipWhitespace()
        if currentByte == UInt8(ascii: "]") {
            position += 1
            return .array(elements)
        }
        repeat {
            elements.append(try parseValue(depth: depth))
        } while try parseSeparator(closing: UInt8(ascii: "]"))
        return .array(elements)
    }

    /// Reads the comma before another member or element and returns true, or the `closing` bracket or brace and
    /// returns false.
    private mutating func parseSeparator(closing: UInt8) throws(WireError) -> Bool {
        skipWhitespace()
        guard let byte = currentByte else { throw .truncated }
        guard byte == UInt8(ascii: ",") || byte == closing else { throw .invalidCharacter(offset: position) }
        position += 1
        return byte == UInt8(ascii: ",")
    }

    /// A string, from its opening quote, with its escapes decoded.
    private mutating func parseString() throws(WireError) -> String {
        try expect(UInt8(ascii: "\""))
        var utf8: [UInt8] = []
        while true {
            let runStart = position
            while let byte = currentByte, byte >= 0x20, byte != UInt8(ascii: "\""), byte != UInt8(ascii: "\\") {
                position += 1
            }
            utf8 += bytes[runStart..<position]
            guard let byte = currentByte else { throw .truncated }
            if byte == UInt8(ascii: "\"") { break }
            // A control character, which a JSON string must escape.
            guard byte == UInt8(ascii: "\\") else { throw .invalidCharacter(offset: position) }
            try parseEscape(into: &utf8)
        }
        position += 1
        // Escapes only add whole characters, so bytes that aren't UTF-8 came in raw.
        guard let string = String(validating: utf8, as: UTF8.self) else { throw .invalidUTF8 }
        return string
    }

    /// Decodes the escape at the backslash, appending the character it names as UTF-8.
    private mutating func parseEscape(into utf8: inout [UInt8]) throws(WireError) {
        let escapeOffset = position
        position += 1
        guard let byte = currentByte else { throw .truncated }
        position += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): utf8.append(byte)
        case UInt8(ascii: "b"): utf8.append(0x08)
        case UInt8(ascii: "f"): utf8.append(0x0C)
        case UInt8(ascii: "n"): utf8.append(0x0A)
        case UInt8(ascii: "r"): utf8.append(0x0D)
        case UInt8(ascii: "t"): utf8.append(0x09)
        case UInt8(ascii: "u"):
            let scalar = try parseUnicodeEscape(at: escapeOffset)
            utf8 += scalar.utf8
        default: throw .invalidCharacter(offset: position - 1)
        }
    }

    /// The character a `\u` escape names, read from after its `u`; `escapeOffset` is where its backslash is.
    ///
    /// A high surrogate must be followed at once by an escaped low one, the pair naming one character. A surrogate
    /// on its own names no character at all, so a string holding one isn't Unicode and can't be signed (RFC 8785
    /// §3.2.2.2).
    private mutating func parseUnicodeEscape(at escapeOffset: Int) throws(WireError) -> Unicode.Scalar {
        let unit = try parseHexUnit()
        var value = UInt32(unit)
        switch unit {
        case 0xD800...0xDBFF:
            guard let next = currentByte else { throw .truncated }
            guard next == UInt8(ascii: "\\") else { throw .invalidCharacter(offset: escapeOffset) }
            guard position + 1 < bytes.count else { throw .truncated }
            guard bytes[position + 1] == UInt8(ascii: "u") else { throw .invalidCharacter(offset: escapeOffset) }
            position += 2
            let low = try parseHexUnit()
            guard (0xDC00...0xDFFF).contains(low) else { throw .invalidCharacter(offset: escapeOffset) }
            value = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
        case 0xDC00...0xDFFF:
            throw .invalidCharacter(offset: escapeOffset)
        default:
            break
        }
        guard let scalar = Unicode.Scalar(value) else { throw .invalidCharacter(offset: escapeOffset) }
        return scalar
    }

    /// Four hex digits, as one UTF-16 code unit.
    private mutating func parseHexUnit() throws(WireError) -> UInt16 {
        var unit: UInt16 = 0
        for _ in 0..<4 {
            guard let byte = currentByte else { throw .truncated }
            guard let digit = Hex.value(of: byte) else { throw .invalidCharacter(offset: position) }
            unit = unit << 4 | UInt16(digit)
            position += 1
        }
        return unit
    }

    /// A number, refusing one a double can't carry: see `WireError.unrepresentableNumber`.
    private mutating func parseNumber() throws(WireError) -> Double {
        let start = position
        let isNegative = currentByte == UInt8(ascii: "-")
        if isNegative { position += 1 }
        let integerDigits = try parseIntegerDigits()
        let fractionDigits = try parseFractionDigits()
        let exponent = try parseExponent()

        // The grammar above is ASCII and a subset of what `Double(_:)` reads, and `Double(_:)` rounds correctly.
        guard let text = String(bytes: bytes[start..<position], encoding: .ascii),
              let number = Double(text), number.isFinite else { throw .unrepresentableNumber }
        if number == 0 {
            // Only zeros may read as zero: any other digit means a number too close to zero for a double.
            let isZero = bytes[integerDigits].allSatisfy { $0 == UInt8(ascii: "0") }
                && bytes[fractionDigits].allSatisfy { $0 == UInt8(ascii: "0") }
            guard isZero else { throw .unrepresentableNumber }
        } else if number.magnitude >= 0x1p53,
                  let magnitude = wholeMagnitude(integerDigits, fractionDigits, exponent: exponent),
                  isNegative == false || magnitude <= 1 << 63 {
            // A 64-bit integer, which the double may only approximate.
            guard JSONValue.canRead(magnitude, as: number.magnitude) else { throw .unrepresentableNumber }
        }
        return number
    }

    /// A number's integer part, and where it is: a lone zero, or digits that don't start with one.
    private mutating func parseIntegerDigits() throws(WireError) -> Range<Int> {
        let start = position
        guard let first = currentByte else { throw .truncated }
        switch first {
        case UInt8(ascii: "0"): position += 1
        case UInt8(ascii: "1")...UInt8(ascii: "9"): skipDigits()
        default: throw .invalidCharacter(offset: position)
        }
        return start..<position
    }

    /// The digits after a number's decimal point, and where they are; none when it has no point.
    private mutating func parseFractionDigits() throws(WireError) -> Range<Int> {
        guard currentByte == UInt8(ascii: ".") else { return position..<position }
        position += 1
        return try parseDigits()
    }

    /// A number's exponent, or zero when it has none.
    private mutating func parseExponent() throws(WireError) -> Int {
        guard currentByte == UInt8(ascii: "e") || currentByte == UInt8(ascii: "E") else { return 0 }
        position += 1
        let isNegative = currentByte == UInt8(ascii: "-")
        if isNegative || currentByte == UInt8(ascii: "+") { position += 1 }
        let digits = try parseDigits()
        var exponent = 0
        for digit in bytes[digits] {
            exponent = min(exponent * 10 + Int(digit - UInt8(ascii: "0")), Self.exponentLimit)
        }
        return isNegative ? -exponent : exponent
    }

    /// The magnitude of the number whose digits are at `integerDigits` and `fractionDigits`, times ten to the
    /// `exponent`, when it's a whole number below 2⁶⁴ however it's written (`9007199254740993`,
    /// `9.007199254740993e15`); nil for a fraction or a larger number.
    private func wholeMagnitude(_ integerDigits: Range<Int>, _ fractionDigits: Range<Int>, exponent: Int) -> UInt64? {
        // The number is all its digits read as one integer, times ten to the `scale`.
        var digits = bytes[integerDigits] + bytes[fractionDigits]
        var scale = exponent - fractionDigits.count
        while digits.last == UInt8(ascii: "0") {
            digits.removeLast()
            scale += 1
        }
        let significant = digits.drop { $0 == UInt8(ascii: "0") }
        // `UInt64.max` has 20 digits.
        guard scale >= 0, significant.count + scale <= 20 else { return nil }
        var magnitude: UInt64 = 0
        let decimalDigits = significant.map { UInt64($0 - UInt8(ascii: "0")) } + repeatElement(0, count: scale)
        for digit in decimalDigits {
            let (shifted, shiftOverflowed) = magnitude.multipliedReportingOverflow(by: 10)
            let (sum, sumOverflowed) = shifted.addingReportingOverflow(digit)
            guard shiftOverflowed == false, sumOverflowed == false else { return nil }
            magnitude = sum
        }
        return magnitude
    }

    /// One or more digits, and where they are.
    private mutating func parseDigits() throws(WireError) -> Range<Int> {
        let start = position
        skipDigits()
        guard position > start else {
            if currentByte == nil { throw .truncated }
            throw .invalidCharacter(offset: position)
        }
        return start..<position
    }

    private mutating func skipDigits() {
        while let byte = currentByte, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
            position += 1
        }
    }

    /// Skips the whitespace JSON allows between tokens: space, tab, line feed and carriage return.
    private mutating func skipWhitespace() {
        while let byte = currentByte,
              byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\n")
                || byte == UInt8(ascii: "\r") {
            position += 1
        }
    }

    /// Moves past `expected`, which must be the next byte.
    private mutating func expect(_ expected: UInt8) throws(WireError) {
        guard let byte = currentByte else { throw .truncated }
        guard byte == expected else { throw .invalidCharacter(offset: position) }
        position += 1
    }

    /// Moves past `literal` (`true`, `false` or `null`), which the next bytes must spell.
    private mutating func expectLiteral(_ literal: String) throws(WireError) {
        for byte in literal.utf8 {
            try expect(byte)
        }
    }

    private var currentByte: UInt8? {
        position < bytes.count ? bytes[position] : nil
    }
}
