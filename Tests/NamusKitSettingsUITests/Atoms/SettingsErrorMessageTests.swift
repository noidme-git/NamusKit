import Foundation
import Testing
@testable import NamusKitSettingsUI

struct SettingsErrorMessageTests {
    static let errors: [SettingsError] = [
        .unknownKey("a"), .holdsNoValue("a"), .notAnAction("a"), .typeMismatch("a"), .outOfRange("a"),
        .unknownOption("a"), .tooLong("a", maximumLength: 20), .empty("a"), .unreadableExport, .unsupportedFormat
    ]

    /// The keys of the kit's String Catalog, read from the package's sources.
    static func catalogKeys() throws -> Set<String> {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitSettingsUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitSettingsUI/Resources/Localizable.xcstrings")
        let catalog = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        let strings = try #require(catalog["strings"] as? [String: Any])
        return Set(strings.keys)
    }

    @Test("Every error has words in the kit's String Catalog, from the kit's bundle", arguments: errors)
    func inCatalog(error: SettingsError) throws {
        let message = error.message
        #expect(try Self.catalogKeys().contains(message.key), "\(message.key)")
    }

    @Test("Too long says the most characters allowed")
    func tooLongCarriesLength() {
        let message = SettingsError.tooLong("a", maximumLength: 20).message
        #expect(message.key == "Use at most %lld characters.")
        #expect(String(localized: message).contains("20"))
    }

    @Test("The catalog holds no words the kit doesn't use")
    func noUnusedWords() throws {
        #expect(try Self.catalogKeys() == Set(Self.errors.map(\.message.key)))
    }
}
