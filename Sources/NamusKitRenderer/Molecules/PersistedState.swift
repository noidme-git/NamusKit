import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitWire

/// Where app state declared `persist` is kept between runs: one JSON object under one key of the app's
/// `KeyValueStore`, written in canonical form.
///
/// Every value state can hold has a stored form: numbers, whole numbers (within ±2⁵³, as state holds them) and flags
/// as JSON, decimals and moments as text, a length of time as its seconds, money as its amount and currency, and
/// records and images as objects. The saved bytes are held to a limit: a save past it is refused, and what was kept
/// before stays. What's read
/// back is untrusted, as anything from disk is: it's parsed strictly, each value is rebuilt from its declared type, and
/// the store holds it to its declaration again before using it.
///
/// It's pure: ``StateStore`` logs what it decides.
struct PersistedState: Sendable {
    /// What a save kept.
    struct SaveResult: Hashable, Sendable {
        /// The keys whose value had no stored form, such as a number that isn't finite, and weren't kept.
        var skippedKeys: [String] = []
        /// Whether the values were written to the store.
        var isSaved = true
        /// How many bytes the values took; zero when they didn't encode.
        var byteCount = 0
    }

    /// The key the values are kept under.
    let key: String
    /// The store they're kept in.
    let store: any KeyValueStore
    /// The most bytes the saved values may take.
    let maximumBytes: Int

    /// Values kept under `key` in `store`, in at most `maximumBytes` bytes.
    init(key: String, store: any KeyValueStore, maximumBytes: Int = RendererLimits.standard.keptStateBytes) {
        self.key = key
        self.store = store
        self.maximumBytes = maximumBytes
    }

    /// The key an app's state is kept under when nothing chose one: by the app's identifier.
    static func key(forApp id: Identifier) -> String {
        "renderer.state.\(id.rawValue)"
    }

    /// The key the state of the project a module loads from `folder` is kept under: known before the project loads,
    /// so a data wipe never waits for it.
    static func key(forModule module: String, folder: String) -> String {
        "renderer.state.\(module).\(folder)"
    }

    /// The kept values, by state key, as stored: empty when nothing is kept, nil when the stored bytes don't parse.
    func load() -> [String: JSONValue]? {
        guard let data = store.load(key) else { return [:] }
        guard case .object(let values)? = try? JSONValue(parsing: data) else { return nil }
        return values
    }

    /// Keeps `values`, replacing what was kept. A value with no stored form is skipped, and the rest are kept, unless
    /// they take more than ``maximumBytes``: then nothing is written, and what was kept stays.
    func save(_ values: [String: Value]) -> SaveResult {
        var object: [String: JSONValue] = [:]
        var result = SaveResult()
        for (key, value) in values {
            guard let stored = Self.json(of: value) else {
                result.skippedKeys.append(key)
                continue
            }
            object[key] = stored
        }
        result.skippedKeys.sort()
        guard let data = try? CanonicalJSONEncoder().encode(JSONValue.object(object)) else {
            result.isSaved = false
            return result
        }
        result.byteCount = data.count
        guard data.count <= maximumBytes else {
            result.isSaved = false
            return result
        }
        store.save(data, to: key)
        return result
    }

    /// Removes everything kept.
    func remove() {
        store.remove(key)
    }

    /// The stored form of `value`; nil for a number that isn't finite or a whole number past ±2⁵³, which state never
    /// holds, or a list or record holding one.
    static func json(of value: Value) -> JSONValue? {
        switch value {
        case .null: return .null
        case .bool(let flag): return .bool(flag)
        case .integer(let whole):
            return whole.magnitude <= ValueCoercion.exactWholeNumbers ? .number(Double(whole)) : nil
        case .number(let number): return number.isFinite ? .number(number) : nil
        case .decimal(let decimal): return .string(decimal.description)
        case .string(let text): return .string(text)
        case .date(let date): return .string(date.formatted(.iso8601))
        case .duration(let duration):
            let (seconds, attoseconds) = duration.components
            return .number(Double(seconds) + Double(attoseconds) / 1e18)
        case .money(let amount, let code):
            return .object(["amount": .string(amount.description), "currency": .string(code)])
        case .list(let items):
            var stored: [JSONValue] = []
            for item in items {
                guard let json = json(of: item) else { return nil }
                stored.append(json)
            }
            return .array(stored)
        case .record(let fields):
            var stored: [String: JSONValue] = [:]
            for (name, field) in fields {
                guard let json = json(of: field) else { return nil }
                stored[name] = json
            }
            return .object(stored)
        }
    }

    /// The value `json` stores for a declaration of `type`, with records rebuilt from `types`; nil when it doesn't
    /// hold one.
    static func value(from json: JSONValue, as type: ValueType, in types: TypeCatalog) -> Value? {
        switch (json, type) {
        case (.null, .optional): .null
        case (_, .optional(let wrapped)): value(from: json, as: wrapped, in: types)
        case (.array(let items), .list(let element)): list(items, of: element, in: types)
        case (.object(let members), _): object(members, as: type, in: types)
        default: scalar(json, as: type, in: types)
        }
    }

    /// A value stored as a JSON scalar: a flag, a number or text.
    private static func scalar(_ json: JSONValue, as type: ValueType, in types: TypeCatalog) -> Value? {
        switch (json, type) {
        case (.bool(let flag), .bool): .bool(flag)
        case (.number(let number), .integer):
            number.magnitude <= Double(ValueCoercion.exactWholeNumbers) ? Int(exactly: number).map(Value.integer) : nil
        case (.number(let number), .number): .number(number)
        case (.number(let seconds), .duration): seconds.isFinite ? .duration(.seconds(seconds)) : nil
        case (.string(let text), .decimal): ValueCoercion.decimal(writtenAs: text).map(Value.decimal)
        case (.string(let text), .string), (.string(let text), .id): .string(text)
        case (.string(let text), .date): ContentRules.date(from: text).map(Value.date)
        case (.string(let text), .named(let name)): types.enumerations[name] != nil ? .string(text) : nil
        default: nil
        }
    }

    /// A value stored as a JSON object: money, an image or a record.
    private static func object(_ members: [String: JSONValue], as type: ValueType, in types: TypeCatalog) -> Value? {
        switch type {
        case .money:
            guard case .string(let amount)? = members["amount"], let decimal = ValueCoercion.decimal(writtenAs: amount),
                  case .string(let code)? = members["currency"] else { return nil }
            return .money(amount: decimal, currencyCode: code)
        case .image:
            return .record(members.compactMapValues { if case .string(let text) = $0 { .string(text) } else { nil } })
        case .named(let name):
            guard let record = types.records[name] else { return nil }
            var fields: [String: Value] = [:]
            for field in record.fields {
                guard let value = value(from: members[field.name.rawValue] ?? .null, as: field.type, in: types) else {
                    return nil
                }
                fields[field.name.rawValue] = value
            }
            return .record(fields)
        default:
            return nil
        }
    }

    private static func list(_ items: [JSONValue], of element: ValueType, in types: TypeCatalog) -> Value? {
        var values: [Value] = []
        for item in items {
            guard let value = value(from: item, as: element, in: types) else { return nil }
            values.append(value)
        }
        return .list(values)
    }
}
