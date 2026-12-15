import Foundation

/// The values a settings file declares (0.1 §10), each with its type, as `settings.k` reads them (8.4.2). The 0.1
/// format's own rules hold the file; this reads only the names and types of its `values`.
enum SettingsValues {
    /// The types the 0.1 format gives a setting.
    private static let types: [String: StaticType] = [
        "bool": .bool, "integer": .integer, "number": .number, "string": .string, "duration": .duration,
        "date": .date
    ]

    /// The values of the settings file `bytes`, by name, or nil when it can't be read as one.
    static func read(_ bytes: [UInt8]) -> [String: StaticType]? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any],
              let values = object["values"] as? [String: Any]
        else { return nil }
        var read: [String: StaticType] = [:]
        for (name, value) in values {
            guard let kind = (value as? [String: Any])?["type"] as? String, let type = types[kind] else { return nil }
            read[name] = type
        }
        return read
    }
}
