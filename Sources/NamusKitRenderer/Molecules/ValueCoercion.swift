import Foundation
import NamusKitLanguage

/// The records and enumerations a running app's values may hold, by name, and the hosts its images may load from:
/// what a value is checked against before it's kept in state, passed to a screen or handed to a component.
struct TypeCatalog: Sendable {
    /// The records, by name.
    var records: [String: RecordType] = [:]
    /// The enumerations, by name.
    var enumerations: [String: EnumerationType] = [:]
    /// The hosts an image may load from, as the manifest names them.
    var imageHosts: Set<String> = []

    /// The types and image hosts `app` was validated with.
    init(_ app: ValidatedApp) {
        records = app.records
        enumerations = app.enumerations
        imageHosts = Set(app.manifest.imageHosts)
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
///
/// Its rules for text are NamusKitLanguage's rules for content, rule for rule: what a content string, an identifier,
/// a currency code, an image's address, a decimal, a moment and a length of time may be written as. The language
/// keeps those rules to itself for now, so they're repeated here, and `ContentRuleAgreementTests` holds the two to the
/// same cases through the language's public `ContentDecoder`. When the language makes them public, this calls them
/// instead.
enum ValueCoercion {
    /// The most characters, as Unicode scalars, an identifier from content holds.
    static let identifierLength = 128
    /// The most UTF-8 bytes an image's address holds.
    static let imageAddressLength = 2_048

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
    private static func scalar(_ value: Value, as type: ValueType) -> Value? {
        let fits = switch (type, value) {
        case (.bool, .bool), (.date, .date), (.duration, .duration): true
        case (.string, .string(let text)): isContentText(text)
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
        case (.number(let number), .integer):
            number.magnitude <= 0x1p53 ? Int(exactly: number).map(Value.integer) : nil
        case (.number(let number), .decimal): Decimal(string: String(number)).map(Value.decimal)
        case (.number(let number), _): .number(number)
        case (.string(let text), .decimal): decimal(text).map(Value.decimal)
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

    // MARK: Text

    /// Whether `text` may be a content string: no control character but a line feed, no DEL or C1 control, and no
    /// bidi embedding, override or isolate, so text can't reorder what's drawn beside it. The left-to-right and
    /// right-to-left marks stay: right-to-left text needs them. How long it may be is its declaration's to say.
    static func isContentText(_ text: String) -> Bool {
        !text.unicodeScalars.contains { scalar in
            (scalar.value < 0x20 && scalar != "\n") || (0x7F...0x9F).contains(scalar.value) || isBidiControl(scalar)
        }
    }

    /// Whether `scalar` embeds, overrides or isolates a direction: U+202A to U+202E, and U+2066 to U+2069.
    static func isBidiControl(_ scalar: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
    }

    /// Whether `scalar` may appear nowhere in an identifier or an address: every C0 and C1 control, DEL, the bidi
    /// controls, and the direction marks.
    static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F, 0x200E, 0x200F, 0x061C, 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }

    /// Whether `text` is an identifier from content: 1 to 128 Unicode scalars, with no control character, direction
    /// control or whitespace.
    static func isIdentifier(_ text: String) -> Bool {
        (1...identifierLength).contains(text.unicodeScalars.count)
            && !text.unicodeScalars.contains { isForbidden($0) || $0.properties.isWhitespace }
    }

    /// Whether `code` is an ISO 4217 currency code: three ASCII capitals.
    static func isCurrencyCode(_ code: String) -> Bool {
        code.utf8.count == 3 && code.utf8.allSatisfy { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) }
    }

    /// A decimal written as text: an optional minus, at most 18 digits in all and 8 after the point, and no leading
    /// zero.
    static func decimal(_ text: String) -> Decimal? {
        let bytes = Array(text.utf8)
        let unsigned = bytes.first == UInt8(ascii: "-") ? bytes.dropFirst() : bytes[...]
        let parts = unsigned.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(isDigit) }) else {
            return nil
        }
        let whole = parts[0]
        let fraction = parts.count == 2 ? parts[1] : []
        guard whole.count + fraction.count <= 18, fraction.count <= 8,
              whole.count == 1 || whole.first != UInt8(ascii: "0") else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    // MARK: Composite values

    /// An image: an `https` address on one of the app's image hosts, and a label that's content text when it has one.
    private static func image(_ value: Value, in types: TypeCatalog) -> Value? {
        guard case .string(let address)? = value[member: "url"], isImageAddress(address, hosts: types.imageHosts)
        else { return nil }
        var fields: [String: Value] = ["url": .string(address), "label": .null]
        switch value[member: "label"] {
        case nil, .null?:
            break
        case .string(let label)? where isContentText(label):
            fields["label"] = .string(label)
        default:
            return nil
        }
        return .record(fields)
    }

    /// Whether `address` is an `https` URL on one of `hosts`, with no user, password or port, and nothing a URL parser
    /// would strip or reinterpret.
    static func isImageAddress(_ address: String, hosts: Set<String>) -> Bool {
        guard address.utf8.count <= imageAddressLength, address.hasPrefix("https://"),
              !address.unicodeScalars.contains(where: { isForbidden($0) || $0 == " " || $0 == "\\" }),
              let components = URLComponents(string: address),
              components.scheme == "https", components.user == nil, components.password == nil, components.port == nil,
              let host = components.host else { return false }
        return hosts.contains(host)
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

    /// A moment written in RFC 3339 with an offset (`Z` or `±hh:mm`), with or without fractions of a second, in at
    /// most 40 bytes. Text without an offset names no moment, so it's refused.
    static func date(_ text: String) -> Date? {
        guard text.utf8.count <= 40, hasOffset(text) else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)
    }

    /// Whether `text` ends in `Z` or a `±hh:mm` offset after a time.
    private static func hasOffset(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.contains(UInt8(ascii: "T")) else { return false }
        if bytes.last == UInt8(ascii: "Z") { return true }
        guard bytes.count >= 6 else { return false }
        let sign = bytes[bytes.count - 6]
        return (sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-")) && bytes[bytes.count - 3] == UInt8(ascii: ":")
    }

    /// A length of time written as ISO 8601's `PnD` (up to 4 digits), or `PT` with hours, minutes and seconds in that
    /// order, each at most once (up to 4, 4 and 6 digits), such as `PT5M` or `PT1H30M`.
    static func duration(_ text: String) -> Duration? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 3, bytes[0] == UInt8(ascii: "P") else { return nil }
        if bytes[1] != UInt8(ascii: "T") {
            guard bytes.last == UInt8(ascii: "D"),
                  let days = number(bytes[1..<(bytes.count - 1)], maximumDigits: 4) else { return nil }
            return .seconds(days * 86_400)
        }
        let units: [UInt8: TimeUnit] = [
            UInt8(ascii: "H"): TimeUnit(order: 1, seconds: 3_600, digits: 4),
            UInt8(ascii: "M"): TimeUnit(order: 2, seconds: 60, digits: 4),
            UInt8(ascii: "S"): TimeUnit(order: 3, seconds: 1, digits: 6)
        ]
        var index = 2
        var total = 0
        var lastUnit = 0
        while index < bytes.count {
            var end = index
            while end < bytes.count, isDigit(bytes[end]) { end += 1 }
            guard end < bytes.count, let unit = units[bytes[end]], unit.order > lastUnit,
                  let count = number(bytes[index..<end], maximumDigits: unit.digits) else { return nil }
            total += count * unit.seconds
            lastUnit = unit.order
            index = end + 1
        }
        return lastUnit == 0 ? nil : .seconds(total)
    }

    /// A unit of a duration's time part: where it comes in the text, how long it is, and how many digits it takes.
    private struct TimeUnit {
        let order: Int
        let seconds: Int
        let digits: Int
    }

    private static func number(_ digits: ArraySlice<UInt8>, maximumDigits: Int) -> Int? {
        guard (1...maximumDigits).contains(digits.count), digits.allSatisfy(isDigit) else { return nil }
        return digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }
}
