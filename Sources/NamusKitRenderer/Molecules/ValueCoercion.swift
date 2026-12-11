import Foundation
import NamusKitLanguage

/// The records and enumerations a running app's values may hold, by name: what a value is checked against before
/// it's kept in state, passed to a screen or handed to a component.
struct TypeCatalog: Sendable {
    /// The records, by name.
    var records: [String: RecordType] = [:]
    /// The enumerations, by name.
    var enumerations: [String: EnumerationType] = [:]

    /// The types `app` was validated with.
    init(_ app: ValidatedApp) {
        records = app.records
        enumerations = app.enumerations
    }

    /// No declared types: only the built-in ones fit.
    init() {}
}

/// Fits values to declared types, and reads literals as them: the one place the renderer decides whether a value is
/// of a type, so state, parameters, arguments and components all hold the same rule.
///
/// It fails closed: a value that doesn't fit gives nil, never a guess. Numbers widen as formulas widen them (a whole
/// number fits a number or a decimal, a decimal fits a number), and a whole value in a number or a decimal fits an
/// integer; nothing else converts. A record keeps only its declared fields.
enum ValueCoercion {
    /// The most characters an identifier from content holds.
    static let identifierLength = 128

    /// `value` as a value of `type`, or nil when it doesn't fit.
    static func coerce(_ value: Value, to type: ValueType, in types: TypeCatalog) -> Value? {
        switch type {
        case .optional(let wrapped):
            value == .null ? .null : coerce(value, to: wrapped, in: types)
        case .bool, .date, .duration, .string, .id, .money:
            scalar(value, as: type)
        case .integer:
            integer(of: value).map(Value.integer)
        case .number:
            double(of: value).map(Value.number)
        case .decimal:
            decimal(of: value).map(Value.decimal)
        case .image:
            image(value)
        case .text:
            nil
        case .named(let name):
            named(value, name, in: types)
        case .list(let element):
            list(value, of: element, in: types)
        }
    }

    /// `value` as it is when it's a valid value of the scalar `type`: clean text, an identifier, a currency code.
    private static func scalar(_ value: Value, as type: ValueType) -> Value? {
        let fits = switch (type, value) {
        case (.bool, .bool), (.date, .date), (.duration, .duration): true
        case (.string, .string(let text)): isClean(text)
        case (.id, .string(let text)): isIdentifier(text)
        case (.money, .money(_, let code)): isCurrencyCode(code)
        default: false
        }
        return fits ? value : nil
    }

    /// A decimal from a decimal or a whole number.
    private static func decimal(of value: Value) -> Decimal? {
        switch value {
        case .decimal(let decimal): decimal
        case .integer(let whole): Decimal(whole)
        default: nil
        }
    }

    /// `value` as a list of `element`, each item fitted; nil when it isn't a list or an item doesn't fit.
    private static func list(_ value: Value, of element: ValueType, in types: TypeCatalog) -> Value? {
        guard case .list(let items) = value else { return nil }
        var fitted: [Value] = []
        fitted.reserveCapacity(items.count)
        for item in items {
            guard let fit = coerce(item, to: element, in: types) else { return nil }
            fitted.append(fit)
        }
        return .list(fitted)
    }

    /// `literal` read as a value of `type`, or nil when it doesn't fit: a number as a whole number, a number or a
    /// decimal, and a string as text, an identifier, an enumeration's case, a decimal, a date or a duration.
    static func read(_ literal: Literal, as type: ValueType, in types: TypeCatalog) -> Value? {
        let value: Value? = switch (literal, type.unwrapped) {
        case (.null, _): type.isOptional ? .null : nil
        case (.bool(let flag), _): .bool(flag)
        case (.number(let number), .integer): Int(exactly: number).map(Value.integer)
        case (.number(let number), .decimal): Decimal(string: String(number)).map(Value.decimal)
        case (.number(let number), _): .number(number)
        case (.string(let text), .decimal): Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
            .map(Value.decimal)
        case (.string(let text), .date): date(text).map(Value.date)
        case (.string(let text), .duration): duration(text).map(Value.duration)
        case (.string(let text), _): .string(text)
        case (.list(let items), .list(let element)): list(items, element, types)
        case (.list, _): nil
        }
        return value.flatMap { coerce($0, to: type, in: types) }
    }

    // MARK: Numbers

    /// A whole number from a whole number, or from a number or a decimal that holds one.
    static func integer(of value: Value) -> Int? {
        switch value {
        case .integer(let whole): whole
        case .number(let number): Int(exactly: number)
        case .decimal(let decimal): wholeNumber(of: decimal)
        default: nil
        }
    }

    /// The whole number `decimal` holds exactly; nil when it has a fraction or is out of range.
    private static func wholeNumber(of decimal: Decimal) -> Int? {
        var value = decimal
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        guard rounded == decimal else { return nil }
        return Int(exactly: NSDecimalNumber(decimal: decimal).doubleValue)
    }

    /// A double from a number, a whole number or a decimal.
    static func double(of value: Value) -> Double? {
        switch value {
        case .number(let number): number.isFinite ? number : nil
        case .integer(let whole): Double(whole)
        case .decimal(let decimal): NSDecimalNumber(decimal: decimal).doubleValue
        default: nil
        }
    }

    // MARK: Text

    /// Whether `text` holds no C0 or C1 control character, DEL, or bidi embedding, override or isolate, as content
    /// strings may not.
    static func isClean(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            if value < 0x20 || (0x7F...0x9F).contains(value) { return false }
            return !(0x202A...0x202E).contains(value) && !(0x2066...0x2069).contains(value)
        }
    }

    /// Whether `text` is an identifier from content: 1 to 128 characters, clean, with no whitespace.
    static func isIdentifier(_ text: String) -> Bool {
        (1...identifierLength).contains(text.count) && isClean(text)
            && !text.unicodeScalars.contains { $0.properties.isWhitespace }
    }

    /// Whether `code` is an ISO 4217 currency code: three ASCII capitals.
    static func isCurrencyCode(_ code: String) -> Bool {
        code.utf8.count == 3 && code.utf8.allSatisfy { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) }
    }

    // MARK: Composite values

    private static func image(_ value: Value) -> Value? {
        guard case .string(let url)? = value[member: "url"], url.hasPrefix("https://"), isClean(url) else {
            return nil
        }
        var fields: [String: Value] = ["url": .string(url)]
        if case .string(let label)? = value[member: "label"], isClean(label) { fields["label"] = .string(label) }
        return .record(fields)
    }

    private static func named(_ value: Value, _ name: String, in types: TypeCatalog) -> Value? {
        if let enumeration = types.enumerations[name] {
            guard case .string(let text) = value, enumeration.cases.contains(where: { $0.rawValue == text }) else {
                return nil
            }
            return value
        }
        guard let record = types.records[name], case .record(let given) = value else { return nil }
        var fields: [String: Value] = [:]
        for field in record.fields {
            let member = given[field.name.rawValue] ?? .null
            guard let fit = coerce(member, to: field.type, in: types) else { return nil }
            fields[field.name.rawValue] = fit
        }
        return .record(fields)
    }

    private static func list(_ items: [Literal], _ element: ValueType, _ types: TypeCatalog) -> Value? {
        var values: [Value] = []
        for item in items {
            guard let value = read(item, as: element, in: types) else { return nil }
            values.append(value)
        }
        return .list(values)
    }

    // MARK: Dates and durations

    /// A moment written in RFC 3339 with an offset, with or without fractions of a second.
    static func date(_ text: String) -> Date? {
        if let date = try? Date(text, strategy: .iso8601) { return date }
        return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// A length of time written as ISO 8601's `PnD` or `PTnHnMnS`, whole numbers only.
    static func duration(_ text: String) -> Duration? {
        var rest = Substring(text)
        guard rest.first == "P" else { return nil }
        rest = rest.dropFirst()
        var seconds: Int64 = 0
        var isTime = false
        var digits = ""
        var sawPart = false
        for character in rest {
            if character == "T", digits.isEmpty, !isTime {
                isTime = true
                continue
            }
            if character.isASCII, character.isNumber {
                digits.append(character)
                continue
            }
            guard let amount = Int64(digits), digits.count <= 9 else { return nil }
            let unit: Int64? = switch (isTime, character) {
            case (false, "D"): 86_400
            case (true, "H"): 3_600
            case (true, "M"): 60
            case (true, "S"): 1
            default: nil
            }
            guard let unit else { return nil }
            seconds += amount * unit
            digits = ""
            sawPart = true
        }
        guard digits.isEmpty, sawPart else { return nil }
        return .seconds(seconds)
    }
}
