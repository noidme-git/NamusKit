import Foundation
import NamusKitWire

/// Rebuilds typed values from content, field by field from the declared types: the one set of rules for content from
/// the network, content bundled with the app, literals written in definitions, and values the app's Swift built, such
/// as a provider's, which it reads as the JSON content would carry for them (``ContentNode``).
///
/// A value is never carried along as it came. A record keeps only its declared fields, so a field a server adds is
/// dropped rather than passed on; a list keeps only the items that fit, counting the ones it drops; every string is
/// held to its type's rule, as ``ContentRules`` states it; and nothing nests deeper than JSON may when it's read.
/// There's no type for a node, a formula, an action, a URL to open or a string key, so no content can ever become one.
struct ContentReader {
    /// How deeply lists, records, money and images nest: as deeply as the arrays and objects of JSON that's read.
    static let maximumDepth = 128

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
    /// The most items the outermost list holds, when it gathers pages; nil for one page's.
    private var outermostListLength: Int?
    /// Whether what's being read nests deeper than ``maximumDepth``, which refuses it as a whole.
    private var isTooDeep = false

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

    /// The value of `type` that `value`, built in Swift, holds as content, or nil when it doesn't fit.
    ///
    /// - Parameter maximumItems: The most items the value's own list holds, when it gathers pages, and never more than
    ///   the limits' `itemsPerList`; nil for the limits' `itemsPerPage`.
    mutating func read(_ value: Value, as type: ValueType, maximumItems: Int?) -> Value? {
        outermostListLength = maximumItems.map { min($0, limits.itemsPerList) }
        defer { outermostListLength = nil }
        return read(value, as: type, isLiteral: false)
    }

    /// The value of `type` a literal written in a definition gives, or nil when it doesn't fit. Literals are held
    /// tighter than content: an integer is a JSON number, never a string of digits.
    mutating func read(_ literal: Literal, as type: ValueType) -> Value? {
        read(Self.json(literal), as: type, isLiteral: true)
    }

    // MARK: Types

    private mutating func read<Node: ContentNode>(_ node: Node, as type: ValueType, isLiteral: Bool) -> Value? {
        isTooDeep = false
        let value = read(node.shape, as: type, depth: 0, isLiteral: isLiteral)
        return isTooDeep ? nil : value
    }

    /// The value of `type` that `shape`, inside `depth` lists and records, holds.
    private mutating func read<Node>(
        _ shape: ContentShape<Node>,
        as type: ValueType,
        depth: Int,
        isLiteral: Bool
    ) -> Value? {
        if shape.nests, depth >= Self.maximumDepth { return tooDeep() }
        switch type {
        case .optional(let wrapped):
            if case .null = shape { return .null }
            return read(shape, as: wrapped, depth: depth, isLiteral: isLiteral)
        case .list(let element):
            return list(shape, of: element, depth: depth, isLiteral: isLiteral)
        case .named(let name):
            if let enumeration = enumerations[name] {
                guard case .string(let text) = shape, enumeration.cases.contains(where: { $0.rawValue == text }) else {
                    return nil
                }
                return .string(text)
            }
            guard let record = records[name] else { return nil }
            return self.record(shape, record, depth: depth, isLiteral: isLiteral)
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .money, .image, .text:
            return scalar(shape, as: type, isLiteral: isLiteral)
        }
    }

    /// Notes that what's being read nests deeper than JSON may, which refuses it as a whole, as the JSON is refused
    /// before it's read.
    private mutating func tooDeep() -> Value? {
        isTooDeep = true
        return nil
    }

    private mutating func list<Node>(
        _ shape: ContentShape<Node>,
        of element: ValueType,
        depth: Int,
        isLiteral: Bool
    ) -> Value? {
        let maximum = depth == 0 ? outermostListLength ?? limits.itemsPerPage : limits.itemsPerPage
        guard case .array(let elements) = shape, elements.count <= maximum else { return nil }
        var kept: [Value] = []
        kept.reserveCapacity(elements.count)
        for item in elements {
            if let value = read(item.shape, as: element, depth: depth + 1, isLiteral: isLiteral) {
                kept.append(value)
            } else if isTooDeep {
                return nil
            } else {
                droppedItems += 1
            }
        }
        return .list(kept)
    }

    private mutating func scalar<Node>(_ shape: ContentShape<Node>, as type: ValueType, isLiteral: Bool) -> Value? {
        switch (type, shape) {
        case (.bool, .bool(let flag)): .bool(flag)
        case (.integer, _): integer(shape, allowsText: !isLiteral).map(Value.integer)
        case (.number, .number(let number)) where number.isFinite: .number(number)
        case (.money, _): money(shape)
        case (.image, _): image(shape)
        // A moment or a length of time a value holds as it is, held to the range its text can name.
        case (.date, .date(let date)) where ContentRules.isValidDate(date): .date(date)
        case (.duration, .duration(let duration)) where ContentRules.isValidDuration(duration): .duration(duration)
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

    private mutating func record<Node>(
        _ shape: ContentShape<Node>,
        _ record: RecordType,
        depth: Int,
        isLiteral: Bool
    ) -> Value? {
        guard case .object(let members) = shape else { return nil }
        var fields: [String: Value] = [:]
        for field in record.fields {
            let member = members[field.name.rawValue]?.shape ?? .null
            guard let value = read(member, as: field.type, depth: depth + 1, isLiteral: isLiteral) else { return nil }
            fields[field.name.rawValue] = value
        }
        droppedFields += members.keys.count(where: { record.field(named: $0) == nil })
        return .record(fields)
    }

    // MARK: Built-in values

    private func integer<Node>(_ shape: ContentShape<Node>, allowsText: Bool) -> Int? {
        switch shape {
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
    private mutating func money<Node>(_ shape: ContentShape<Node>) -> Value? {
        guard case .object(let members) = shape,
              case .string(let amountText)? = members["amount"]?.shape,
              let amount = ContentRules.decimal(from: amountText),
              case .string(let currency)? = members["currency"]?.shape, ContentRules.isValidCurrencyCode(currency)
        else { return nil }
        droppedFields += members.keys.count(where: { !Self.moneyMembers.contains($0) })
        return .money(amount: amount, currencyCode: currency)
    }

    /// An image: its `url` and `label`, and any other member dropped and counted, as a record's.
    private mutating func image<Node>(_ shape: ContentShape<Node>) -> Value? {
        guard case .object(let members) = shape, case .string(let address)? = members["url"]?.shape,
              ContentRules.isValidImageAddress(address, hosts: imageHosts) else { return nil }
        var fields: [String: Value] = ["url": .string(address), "label": .null]
        switch members["label"]?.shape {
        case nil, .null?:
            break
        case .string(let text)? where isContentString(text):
            fields["label"] = .string(text)
        default:
            return nil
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
