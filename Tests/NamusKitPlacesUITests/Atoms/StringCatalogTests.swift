import Foundation
import Testing

/// The kit's String Catalog, read from its file: every word the kit shows is in it, with a comment for translators, in
/// every language NamusKitUI ships, and each language keeps the arguments.
@Suite("The kit's String Catalog")
struct StringCatalogTests {
    /// The words the kit's code shows, in `Words`.
    static let keys: Set<String> = [
        // A live location share.
        "Starting live location…", "Sharing live location", "%@ left", "Live location ended", "You stopped sharing",
        "Stopped: location access is off", "Stopped: your location isn't available", "Stopped to save battery",
        "Sharing stopped: it couldn't carry on",
        // How precisely a location goes.
        "Exact", "Neighbourhood", "District", "Your exact location", "Within about %@",
        // The nearby channels.
        "Here", "North", "North-east", "East", "South-east", "South", "South-west", "West", "North-west"
    ]

    /// The strings of the catalog at `path` from the package's root, by key.
    static func strings(at path: String) throws -> [String: [String: Any]] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitPlacesUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: path)
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(catalog?["strings"] as? [String: [String: Any]])
    }

    /// The kit's own strings, by key.
    static func strings() throws -> [String: [String: Any]] {
        try strings(at: "Sources/NamusKitPlacesUI/Resources/Localizable.xcstrings")
    }

    /// The languages of a word in a catalog.
    static func languages(of entry: [String: Any]) -> Set<String> {
        Set((entry["localizations"] as? [String: Any] ?? [:]).keys)
    }

    @Test("Every word the kit shows is in the catalog, with a comment, and nothing else is")
    func keysAndComments() throws {
        let strings = try Self.strings()
        #expect(Set(strings.keys) == Self.keys)
        for (key, entry) in strings {
            let comment = entry["comment"] as? String ?? ""
            #expect(comment.isEmpty == false, "\(key) has no comment")
        }
    }

    /// The kit's words show on NamusKitUI's screens, beside NamusKitUI's own: a word in fewer languages reads in
    /// English among words in the person's language, and VoiceOver switches language between them.
    @Test("Every word ships in every language NamusKitUI ships, and no other")
    func languages() throws {
        let shipped = try Self.strings(at: "Sources/NamusKitUI/Resources/Localizable.xcstrings").values
            .reduce(into: Set<String>()) { languages, entry in languages.formUnion(Self.languages(of: entry)) }
        #expect(shipped.contains("en"))
        for (key, entry) in try Self.strings() {
            #expect(Self.languages(of: entry) == shipped, "\(key)")
        }
    }

    @Test("Every language keeps a key's arguments")
    func arguments() throws {
        for (key, entry) in try Self.strings() {
            let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
            #expect(localizations["en"] != nil, "\(key) has no English")
            for (language, localization) in localizations {
                let unit = localization["stringUnit"] as? [String: Any]
                let value = try #require(unit?["value"] as? String, "\(key) in \(language)")
                #expect(value.isEmpty == false, "\(key) in \(language)")
                #expect(
                    value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count,
                    "\(key) in \(language)"
                )
            }
        }
    }
}
