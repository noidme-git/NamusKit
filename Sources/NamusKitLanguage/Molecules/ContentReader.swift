import Foundation
import NamusKitWire

/// Rebuilds typed values from JSON, field by field from the declared types: the one set of rules for content from
/// the network, content bundled with the app, and literals written in definitions.
///
/// A value is never carried along as it came. A record keeps only its declared fields, so a field a server adds is
/// dropped rather than passed on; a list keeps only the items that fit, counting the ones it drops; every string is
/// held to its type's rule, as ``ContentRules`` states it. There's no type for a node, a formula, an action, a URL to
/// open or a string key, so no content can ever become one.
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
            return list(json, of: element, isLiteral: isLiteral)
        case .named(let name):
            if let enumeration = enumerations[name] {
                guard case .string(let text) = json, enumeration.cases.contains(where: { $0.rawValue == text }) else {
                    return nil
                }
                return .string(text)
            }
            guard let record = records[name] else { return nil }
            return self.record(json, record, isLiteral: isLiteral)
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .money, .image, .text:
            return scalar(json, as: type, isLiteral: isLiteral)
        }
    }

    private mutating func list(_ json: JSONValue, of element: ValueType, isLiteral: Bool) -> Value? {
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
    }

    private mutating func scalar(_ json: JSONValue, as type: ValueType, isLiteral: Bool) -> Value? {
        switch (type, json) {
        case (.bool, .bool(let flag)): .bool(flag)
        case (.integer, _): integer(json, allowsText: !isLiteral).map(Value.integer)
        case (.number, .number(let number)) where number.isFinite: .number(number)
        case (.money, _): money(json)
        case (.image, _): image(json)
        case (.decimal, .string(let text)), (.string, .string(let text)), (.id, .string(let text)),
             (.date, .string(let text)), (.duration, .string(let text)):
            self.text(text, as: type)
        // Words are never content.
        default: nil
        }
    }

    /// The value of a type written as a string in JSON.
    private func text(_ text: String, as type: ValueType) -> Value? {
        switch type {
        case .decimal: ContentRules.decimal(from: text).map(Value.decimal)
        case .string: isContentString(text) ? .string(text) : nil
        case .id:
            ContentRules.isValidIdentifier(text, maximumLength: limits.contentIdentifierLength) ? .string(text) : nil
        case .date: ContentRules.date(from: text).map(Value.date)
        case .duration: ContentRules.duration(from: text).map(Value.duration)
        default: nil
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

    /// An amount of money: its `amount` and `currency`, and any other member dropped and counted, as a record's.
    private mutating func money(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json,
              case .string(let amountText)? = members["amount"], let amount = ContentRules.decimal(from: amountText),
              case .string(let currency)? = members["currency"], ContentRules.isValidCurrencyCode(currency)
        else { return nil }
        droppedFields += members.keys.count(where: { !Self.moneyMembers.contains($0) })
        return .money(amount: amount, currencyCode: currency)
    }

    /// An image: its `url` and `label`, and any other member dropped and counted, as a record's.
    private mutating func image(_ json: JSONValue) -> Value? {
        guard case .object(let members) = json, case .string(let address)? = members["url"],
              ContentRules.isValidImageAddress(address, hosts: imageHosts) else { return nil }
        var fields: [String: Value] = ["url": .string(address), "label": .null]
        if let label = members["label"], label != .null {
            guard case .string(let text) = label, isContentString(text) else { return nil }
            fields["label"] = .string(text)
        }
        droppedFields += members.keys.count(where: { !Self.imageMembers.contains($0) })
        return .record(fields)
    }

    /// The members money is read from.
    private static let moneyMembers: Set<String> = ["amount", "currency"]
    /// The members an image is read from.
    private static let imageMembers: Set<String> = ["url", "label"]

    // MARK: Strings

    /// Text from content: a valid string (``ContentRules/isValidString(_:)``) of at most the limits' length.
    private func isContentString(_ text: String) -> Bool {
        text.unicodeScalars.count <= limits.contentStringLength && ContentRules.isValidString(text)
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
