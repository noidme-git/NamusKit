import Foundation
import NamusKitLanguage

/// The records and enumerations a running app's values may hold, by name, the hosts its images may load from, and how
/// long its identifiers may be: what a value is checked against before it's kept in state, passed to a screen or
/// handed to a component.
struct TypeCatalog: Sendable {
    /// The records, by name.
    var records: [String: RecordType] = [:]
    /// The enumerations, by name.
    var enumerations: [String: EnumerationType] = [:]
    /// The hosts an image may load from, as the manifest names them.
    var imageHosts: Set<String> = []
    /// The most Unicode scalars an identifier holds.
    var identifierLength = Limits.standard.contentIdentifierLength

    /// The types, image hosts and identifier length `app` was validated with.
    init(_ app: ValidatedApp) {
        records = app.records
        enumerations = app.enumerations
        imageHosts = Set(app.manifest.imageHosts)
        identifierLength = app.limits.contentIdentifierLength
    }

    /// No declared types: only the built-in ones fit.
    init() {}
}

/// Fits the values the app's own formulas computed to declared types, and reads literals as them: the one place the
/// renderer decides whether such a value is of a type, so state, parameters, arguments and components all hold the
/// same rule.
///
/// It fails closed: a value that doesn't fit gives nil, never a guess. Numbers widen as formulas widen them (a whole
/// number fits a number or a decimal, a decimal fits a number), and a whole value in a number or a decimal fits an
/// integer; nothing else converts. An integer is a whole number within ±2⁵³, as the language defines it, so it stays
/// exact as a number too: formulas compute in 64 bits, and a result past that range fits no integer. A record keeps
/// only its declared fields.
///
/// What text, an identifier, a currency code and an image's address may hold, and how a literal writes a decimal, a
/// moment or a length of time, it takes from NamusKitLanguage's `ContentRules`. How long text may be isn't held here
/// but where it's kept: state holds it to its declared `maxLength`, or the standard length when it declares none, and
/// words to the length the words formatter allows. A computed number, moment or length of time is as the formulas
/// computed it: a decimal keeps the digits arithmetic gave it, and a moment or a length of time may lie past what
/// content can write. That's not a door for values from outside the formulas: an endpoint's response, a loader's
/// values and a capability's result are rebuilt as content by the runtime's `ContentDecoder` before any formula reads
/// them.
enum ValueCoercion {
    /// `value` as a value of `type`, or nil when it doesn't fit.
    static func coerce(_ value: Value, to type: ValueType, in types: TypeCatalog) -> Value? {
        switch type {
        case .optional(let wrapped):
            value == .null ? .null : coerce(value, to: wrapped, in: types)
        case .bool, .date, .duration, .string, .id, .money:
            scalar(value, as: type, in: types)
        case .integer:
            integer(of: value).flatMap { $0.magnitude <= exactWholeNumbers ? .integer($0) : nil }
        case .number:
            double(of: value).map(Value.number)
        case .decimal:
            decimal(of: value).map(Value.decimal)
        case .image:
            image(value, in: types)
        case .text:
            nil
        case .named(let name):
            named(value, name, in: types)
        case .list(let element):
            list(value, of: element, in: types)
        }
    }

    /// `value` as it is when it's a valid value of the scalar `type`: clean text, an identifier, a currency code.
    private static func scalar(_ value: Value, as type: ValueType, in types: TypeCatalog) -> Value? {
        let fits = switch (type, value) {
        case (.bool, .bool), (.date, .date), (.duration, .duration): true
        case (.string, .string(let text)): ContentRules.isValidString(text)
        case (.id, .string(let text)): ContentRules.isValidIdentifier(text, maximumLength: types.identifierLength)
        case (.money, .money(_, let code)): ContentRules.isValidCurrencyCode(code)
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
        case (.number(let number), .integer):
            number.magnitude <= 0x1p53 ? Int(exactly: number).map(Value.integer) : nil
        case (.number(let number), .decimal): decimal(writtenAs: String(number)).map(Value.decimal)
        case (.number(let number), _): .number(number)
        case (.string(let text), .decimal): ContentRules.decimal(from: text).map(Value.decimal)
        case (.string(let text), .date): ContentRules.date(from: text).map(Value.date)
        case (.string(let text), .duration): ContentRules.duration(from: text).map(Value.duration)
        case (.string(let text), _): .string(text)
        case (.list(let items), .list(let element)): list(items, element, types)
        case (.list, _): nil
        }
        return value.flatMap { coerce($0, to: type, in: types) }
    }

    // MARK: Numbers

    /// The largest magnitude an integer may have: 2⁵³, the largest whole number a double, and so a JSON number, carries
    /// exactly.
    static let exactWholeNumbers = 9_007_199_254_740_992

    /// The decimal `text` writes as Swift writes a number: an optional minus, digits, a point and digits, and an
    /// exponent, the last two optional, such as `12`, `-0.5` or `1e-05`; nil for any other text, a prefix of a number
    /// included (`12abc`, `1,5`, ` 7`). Read the same in every locale: the point is always `.`.
    static func decimal(writtenAs text: String) -> Decimal? {
        guard isNumberText(text) else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Whether the whole of `text` is `-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?`.
    private static func isNumberText(_ text: String) -> Bool {
        var rest = text.utf8[...]
        func skip(_ byte: Character) -> Bool {
            guard let first = rest.first, first == byte.asciiValue else { return false }
            rest = rest.dropFirst()
            return true
        }
        func digits() -> Bool {
            let count = rest.prefix { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }.count
            rest = rest.dropFirst(count)
            return count > 0
        }
        _ = skip("-")
        guard digits() else { return false }
        if skip("."), !digits() { return false }
        if skip("e") || skip("E") {
            if !skip("+") { _ = skip("-") }
            guard digits() else { return false }
        }
        return rest.isEmpty
    }

    /// A whole number from a whole number, or from a number or a decimal that holds one.
    static func integer(of value: Value) -> Int? {
        switch value {
        case .integer(let whole): whole
        case .number(let number): Int(exactly: number)
        case .decimal(let decimal): wholeNumber(of: decimal)
        default: nil
        }
    }

    /// The whole number `decimal` holds exactly; nil when it has a fraction or is past `Int`'s range. Converted
    /// through its digits, never a double, so a whole decimal past 2⁵³ stays the number it is.
    static func wholeNumber(of decimal: Decimal) -> Int? {
        guard decimal.isFinite else { return nil }
        var value = decimal
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        guard rounded == decimal, let whole = Int(rounded.description), Decimal(whole) == decimal else { return nil }
        return whole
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

    // MARK: Composite values

    /// An image: an `https` address on one of the app's image hosts, and a label that's content text when it has one.
    private static func image(_ value: Value, in types: TypeCatalog) -> Value? {
        guard case .string(let address)? = value[member: "url"],
              ContentRules.isValidImageAddress(address, hosts: types.imageHosts) else { return nil }
        var fields: [String: Value] = ["url": .string(address), "label": .null]
        switch value[member: "label"] {
        case nil, .null?:
            break
        case .string(let label)? where ContentRules.isValidString(label):
            fields["label"] = .string(label)
        default:
            return nil
        }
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
}
