import Foundation
import NamusKitWire

/// Rebuilds typed values from JSON, field by field from the declared types: the one set of rules for content from
/// the network, content bundled with the app, and literals written in definitions.
///
/// A value is never carried along as it came. A record keeps only its declared fields, so a field a server adds is
/// dropped rather than passed on; a list keeps only the items that fit, counting the ones it drops; every string is
/// held to its type's rule. There's no type for a node, a formula, an action, a URL to open or a string key, so no
/// content can ever become one.
struct ContentReader {
    /// The records content may hold, by name.
    let records: [String: RecordType]
    /// The enumerations content may hold, by name.
    let enumerations: [String: EnumerationType]
    /// The hosts an image may load from.
    let imageHosts: Set<String>
    /// The bounds strings and lists are held to.
    let limits: Limits

    /// How many list items didn't fit their type and were dropped.
    private(set) var droppedItems = 0
    /// How many fields no record declares were dropped.
    private(set) var droppedFields = 0

    init(
        records: [String: RecordType],
        enumerations: [String: EnumerationType],
        imageHosts: Set<String>,
        limits: Limits
    ) {
        self.records = records
        self.enumerations = enumerations
        self.imageHosts = imageHosts
        self.limits = limits
    }

    /// The value of `type` that `json` holds, or nil when it doesn't fit.
    mutating func read(_ json: JSONValue, as type: ValueType) -> Value? {
        read(json, as: type, isLiteral: false)
    }

    /// The value of `type` a literal written in a definition gives, or nil when it doesn't fit. Literals are held
    /// tighter than content: an integer is a JSON number, never a string of digits.
    mutating func read(_ literal: Literal, as type: ValueType) -> Value? {
        read(Self.json(literal), as: type, isLiteral: true)
    }

    // MARK: Types

    private mutating func read(_ json: JSONValue, as type: ValueType, isLiteral: Bool) -> Value? {
        switch type {
        case .optional(let wrapped):
            if json == .null { return .null }
            return read(json, as: wrapped, isLiteral: isLiteral)
        case .list(let element):
            guard case .array(let elements) = json, elements.count <= limits.itemsPerPage else { return nil }
            var kept: [Value] = []
            kept.reserveCapacity(elements.count)
            for item in elements {
                if let value = read(item, as: element, isLiteral: isLiteral) {
                    kept.append(value)
                } else {
                    droppedItems += 1
                }
            }
            return .list(kept)
        case .bool:
            guard case .bool(let flag) = json else { return nil }
            return .bool(flag)
        case .integer:
            return integer(json, allowsText: !isLiteral).map(Value.integer)
        case .number:
            guard case .number(let number) = json, number.isFinite else { return nil }
            return .number(number)
        case .decimal:
            guard case .string(let text) = json else { return nil }
            return Self.decimal(from: text).map(Value.decimal)
        case .string:
            guard case .string(let text) = json, isContentString(text) else { return nil }
            return .string(text)
        case .id:
            guard case .string(let text) = json, isContentIdentifier(text) else { return nil }
            return .string(text)
        case .date:
            guard case .string(let text) = json else { return nil }
            return DateText.date(from: text).map(Value.date)
        case .duration:
            guard case .string(let text) = json else { return nil }
            return DurationText.duration(from: text).map(Value.duration)
        case .price:
            return price(json)
        case .image:
            return image(json)
        case .stockStatus:
            return stockStatus(json)
        case .deliveryStatus:
            guard case .string(let text) = json, ValueType.deliveryStatuses.contains(text) else { return nil }
            return .string(text)
        case .ratingSummary:
            return ratingSummary(json)
        case .presence:
            return presence(json)
        case .text:
            // Words are never content.
            return nil
        case .named(let name):
            if let enumeration = enumerations[name] {
                guard case .string(let text) = json, enumeration.cases.contains(where: { $0.rawValue == text }) else {
                    return nil
                }
                return .string(text)
            }
            guard let record = records[name] else { return nil }
            return self.record(json, record, isLiteral: isLiteral)
        }
    }

    private mutating func record(_ json: JSONValue, _ record: RecordType, isLiteral: Bool) -> Value? {
        guard case .object(let members) = json else { return nil }
        var fields: [String: Value] = [:]
        for field in record.fields {
            let member = members[field.name.rawValue] ?? .null
            guard let value = read(member, as: field.type, isLiteral: isLiteral) else { return nil }
            fields[field.name.rawValue] = value
        }
        droppedFields += members.keys.count(where: { record.field(named: $0) == nil })
        return .record(fields)
    }

    // MARK: Built-in values

    private func integer(_ json: JSONValue, allowsText: Bool) -> Int? {
        switch json {
        case .number(let number):
            guard number.magnitude <= 0x1p53, let integer = Int(exactly: number) else { return nil }
            return integer
        case .string(let text) where allowsText:
            // Integers beyond 2⁵³ travel as strings: an optional minus, then up to 19 digits, no leading zero.
            let bytes = Array(text.utf8)
            let digits = bytes.first == UInt8(ascii: "-") ? bytes.dropFirst() : bytes[...]
            guard (1...19).contains(digits.count), digits.allSatisfy(ASCII.isDigit),
                  digits.count == 1 || digits.first != UInt8(ascii: "0") else { return nil }
            return Int(text)
        default:
            return nil
        }
    }

    /// A decimal written as text: an optional minus, at most 18 digits in all, at most 8 after the point.
    static func decimal(from text: String) -> Decimal? {
        let bytes = Array(text.utf8)
        let unsigned = bytes.first == UInt8(ascii: "-") ? bytes.dropFirst() : bytes[...]
        let parts = unsigned.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(ASCII.isDigit) }) else {
            return nil
        }
        let whole = parts[0]
        let fraction = parts.count == 2 ? parts[1] : []
        guard whole.count + fraction.count <= 18, fraction.count <= 8,
              whole.count == 1 || whole.first != UInt8(ascii: "0") else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func price(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json,
              case .string(let amountText)? = members["amount"], let amount = Self.decimal(from: amountText),
              case .string(let currency)? = members["currency"], Self.isCurrencyCode(currency) else { return nil }
        return .price(amount: amount, currencyCode: currency)
    }

    static func isCurrencyCode(_ text: String) -> Bool {
        text.utf8.count == 3 && text.utf8.allSatisfy(ASCII.isUppercase)
    }

    private func image(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json, case .string(let address)? = members["url"],
              isImageAddress(address) else { return nil }
        var fields: [String: Value] = ["url": .string(address), "label": .null]
        if let label = members["label"], label != .null {
            guard case .string(let text) = label, isContentString(text) else { return nil }
            fields["label"] = .string(text)
        }
        return .record(fields)
    }

    /// Whether `address` is an `https` URL on one of the image hosts, with no user, password or port, and nothing
    /// a URL parser would strip or reinterpret.
    private func isImageAddress(_ address: String) -> Bool {
        guard address.utf8.count <= 2_048, address.hasPrefix("https://"),
              !address.unicodeScalars.contains(where: { TextScan.isForbidden($0) || $0 == " " || $0 == "\\" }),
              let components = URLComponents(string: address),
              components.scheme == "https", components.user == nil, components.password == nil, components.port == nil,
              let host = components.host else { return false }
        return imageHosts.contains(host)
    }

    private func stockStatus(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json, case .string(let status)? = members["status"],
              ValueType.stockStatuses.contains(status) else { return nil }
        var remaining = Value.null
        if status == "limited" {
            guard let count = members["remaining"].flatMap({ integer($0, allowsText: false) }), count >= 0 else {
                return nil
            }
            remaining = .integer(count)
        }
        let isAvailable = status == "inStock" || status == "limited"
        return .record(["status": .string(status), "remaining": remaining, "isAvailable": .bool(isAvailable)])
    }

    private func ratingSummary(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json, case .number(let average)? = members["average"],
              (0...5).contains(average),
              let count = members["count"].flatMap({ integer($0, allowsText: false) }), count >= 0 else { return nil }
        return .record(["average": .number(average), "count": .integer(count)])
    }

    private func presence(_ json: JSONValue) -> Value? {
        switch json {
        case .string(let text) where ValueType.presences.contains(text):
            return .record(["status": .string(text), "isOnline": .bool(text == "online"), "lastSeen": .null])
        case .object(let members):
            guard case .string(let text)? = members["lastSeen"], let date = DateText.date(from: text) else {
                return nil
            }
            return .record(["status": .string("lastSeen"), "isOnline": .bool(false), "lastSeen": .date(date)])
        default:
            return nil
        }
    }

    // MARK: Strings

    /// Text from content: at most the limit, with no control character but a line feed, and no DEL.
    private func isContentString(_ text: String) -> Bool {
        text.unicodeScalars.count <= limits.contentStringLength
            && !text.unicodeScalars.contains { ($0.value < 0x20 && $0 != "\n") || (0x7F...0x9F).contains($0.value) }
    }

    /// An identifier from content: 1 to 128 characters, with no control character, space or bidi override.
    private func isContentIdentifier(_ text: String) -> Bool {
        (1...limits.contentIdentifierLength).contains(text.unicodeScalars.count)
            && !text.unicodeScalars.contains { TextScan.isForbidden($0) || $0.properties.isWhitespace }
    }

    /// The JSON a literal is written as.
    static func json(_ literal: Literal) -> JSONValue {
        switch literal {
        case .null: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .list(let elements): .array(elements.map(json))
        }
    }
}
