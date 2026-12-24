import Foundation
import Testing

/// The kit's String Catalog, read from its file: every word the kit shows is in it, in English, with a comment for
/// translators. Each language keeps a word's placeholders: StringPlaceholderTests checks every kit's catalogue.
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

    @Test("Every word the kit shows is in the catalog, in English, with a comment, and nothing else is")
    func keysAndComments() throws {
        let strings = try Self.strings()
        #expect(Set(strings.keys) == Set(Self.keys))
        for (key, entry) in strings {
            let comment = entry["comment"] as? String ?? ""
            #expect(comment.isEmpty == false, "\(key) has no comment")
            let localizations = entry["localizations"] as? [String: Any]
            #expect(localizations?["en"] != nil, "\(key) has no English")
        }
    }
}
