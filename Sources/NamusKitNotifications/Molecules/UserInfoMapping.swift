import Foundation
import NamusKitWire

// A notification's user info as the system keeps it: the app's values as JSON, which the system keeps as a property
// list, and the keys that belong to the system and to this kit. Every function here is pure.

extension NotificationContent {
    /// The key of a push's own dictionary, which belongs to the system.
    static let systemPayloadKey = "aps"

    /// The key the system keeps ``person`` under in the user info.
    static let personKey = "notifications.person"

    /// The user info the system keeps for the content: its ``userInfo``, with ``person`` under the person's key in
    /// place of any value given under it.
    var systemUserInfo: [String: JSONValue] {
        var values = userInfo
        values[Self.personKey] = person.map { .string($0.rawValue) }
        return values
    }

    /// The keys of the user info the app's ``userInfo`` never holds: the push's own dictionary, and the person's.
    static let ownKeys: Set<String> = [systemPayloadKey, personKey]

    /// The values of `userInfo` under keys that are text, as JSON, except the push's own `aps` dictionary and the
    /// person's key. Values that aren't JSON, such as dates or data, are left out, as are those inside arrays and
    /// objects.
    static func values(of userInfo: [AnyHashable: Any]) -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        for (key, value) in userInfo {
            guard let key = key.base as? String, !ownKeys.contains(key) else { continue }
            values[key] = JSONValue(propertyList: value)
        }
        return values
    }

    /// `current` with the values changed from `old` to `new`: keys only `old` has are removed, keys whose value
    /// changed or that only `new` has are set, and everything else, the push's `aps` dictionary included, stays.
    static func userInfo(
        _ current: [AnyHashable: Any],
        changedFrom old: [String: JSONValue],
        to new: [String: JSONValue]
    ) -> [AnyHashable: Any] {
        var result = current
        for key in old.keys where new[key] == nil {
            result[key] = nil
        }
        for (key, value) in new where old[key] != value {
            result[key] = value.propertyList
        }
        return result
    }
}

extension JSONValue {
    /// The JSON value a property-list value stands for, or nil for one JSON has no form of, such as a date or data.
    init?(propertyList value: Any) {
        switch value {
        case let text as String:
            self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if number.doubleValue.isFinite {
                self = .number(number.doubleValue)
            } else {
                return nil
            }
        case let array as [Any]:
            self = .array(array.compactMap(JSONValue.init(propertyList:)))
        case let object as [String: Any]:
            self = .object(object.compactMapValues(JSONValue.init(propertyList:)))
        case is NSNull:
            self = .null
        default:
            return nil
        }
    }

    /// The value as a property list, which the system keeps a notification's user info as; nil for `null`, which a
    /// property list has no form of, so it's left out.
    var propertyList: Any? {
        switch self {
        case .null:
            nil
        case .bool(let value):
            value
        case .number(let value):
            value
        case .string(let value):
            value
        case .array(let values):
            values.compactMap(\.propertyList)
        case .object(let values):
            values.compactMapValues(\.propertyList)
        }
    }

    /// The value as the system keeps it and reads it back: without the nulls a property list can't hold.
    var withoutNulls: JSONValue? {
        switch self {
        case .null:
            nil
        case .bool, .number, .string:
            self
        case .array(let values):
            .array(values.compactMap(\.withoutNulls))
        case .object(let values):
            .object(values.compactMapValues(\.withoutNulls))
        }
    }
}
