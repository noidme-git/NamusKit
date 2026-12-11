import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitWire

/// Where app state declared `persist` is kept between runs: one JSON object under one key of the app's
/// `KeyValueStore`, written in canonical form.
///
/// What's read back is untrusted, as anything from disk is: it's parsed strictly, each value is rebuilt from its
/// declared type, and the store holds it to its declaration again before using it. Values of a type with no stored
/// form here (a record, money, an image or a duration) aren't kept.
struct PersistedState: Sendable {
    /// The key the values are kept under.
    let key: String
    /// The store they're kept in.
    let store: any KeyValueStore

    /// The key the renderer keeps the state of the project in `folder` under.
    static func key(forProjectIn folder: String) -> String {
        "renderer.state.\(folder)"
    }

    /// The kept values, by state key, as stored; empty when nothing is kept or the stored bytes don't parse.
    func load() -> [String: JSONValue] {
        guard let data = store.load(key), case .object(let values)? = try? JSONValue(parsing: data) else {
            return [:]
        }
        return values
    }

    /// Keeps `values`, replacing what was kept. Returns false, and keeps nothing, when a value has no stored form.
    func save(_ values: [String: Value]) -> Bool {
        var object: [String: JSONValue] = [:]
        for (key, value) in values {
            guard let stored = Self.json(of: value) else { return false }
            object[key] = stored
        }
        guard let data = try? CanonicalJSONEncoder().encode(JSONValue.object(object)) else { return false }
        store.save(data, to: key)
        return true
    }

    /// Removes everything kept.
    func remove() {
        store.remove(key)
    }

    /// The stored form of `value`; nil for a value with none.
    static func json(of value: Value) -> JSONValue? {
        switch value {
        case .null: return .null
        case .bool(let flag): return .bool(flag)
        case .integer(let whole): return .number(Double(whole))
        case .number(let number): return number.isFinite ? .number(number) : nil
        case .decimal(let decimal): return .string(decimal.description)
        case .string(let text): return .string(text)
        case .date(let date): return .string(date.formatted(.iso8601))
        case .list(let items):
            var stored: [JSONValue] = []
            for item in items {
                guard let json = json(of: item) else { return nil }
                stored.append(json)
            }
            return .array(stored)
        case .duration, .money, .record: return nil
        }
    }

    /// The value `json` stores for a declaration of `type`; nil when it doesn't hold one.
    static func value(from json: JSONValue, as type: ValueType) -> Value? {
        switch (json, type) {
        case (.null, .optional): return .null
        case (_, .optional(let wrapped)): return value(from: json, as: wrapped)
        case (.bool(let flag), .bool): return .bool(flag)
        case (.number(let number), .integer):
            guard number.magnitude <= 9_007_199_254_740_992 else { return nil }
            return Int(exactly: number).map(Value.integer)
        case (.number(let number), .number): return .number(number)
        case (.string(let text), .decimal): return Decimal(string: text).map(Value.decimal)
        case (.string(let text), .string), (.string(let text), .id), (.string(let text), .named): return .string(text)
        case (.string(let text), .date): return ValueCoercion.date(text).map(Value.date)
        case (.array(let items), .list(let element)):
            var values: [Value] = []
            for item in items {
                guard let value = value(from: item, as: element) else { return nil }
                values.append(value)
            }
            return .list(values)
        default: return nil
        }
    }
}
