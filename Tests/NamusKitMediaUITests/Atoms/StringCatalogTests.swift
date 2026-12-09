import Foundation
import Testing

/// The kit's String Catalog, read from its file: every word the kit shows is in it, with a comment for translators,
/// and each language keeps the arguments.
@Suite("The kit's String Catalog")
struct StringCatalogTests {
    /// The words the kit's code shows.
    static let keys = ["Today", "Yesterday", "Photo, %@", "Video, %@"]

    /// The catalog's strings, by key.
    static func strings() throws -> [String: [String: Any]] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitMediaUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitMediaUI/Resources/Localizable.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(catalog?["strings"] as? [String: [String: Any]])
    }

    @Test("Every word the kit shows is in the catalog, with a comment, and nothing else is")
    func keysAndComments() throws {
        let strings = try Self.strings()
        #expect(Set(strings.keys) == Set(Self.keys))
        for (key, entry) in strings {
            let comment = entry["comment"] as? String ?? ""
            #expect(comment.isEmpty == false, "\(key) has no comment")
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
                #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count)
            }
        }
    }
}
