import Foundation
import Testing
@testable import NamusKitChatsUI

/// The kit's words that hold a count: read from its String Catalog's file, and as a build compiled them.
///
/// An unnamed group of five read "Ana, Ben, Cleo, Dev, and 1 others": the catalogue had no entry for how many others,
/// so its key's one English form stood for every count, in every language.
struct StringCatalogTests {
    /// The catalogue's languages, by its entry for "N others": each language's forms by plural category.
    static func othersForms() throws -> [String: [String: String]] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitChatsUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitChatsUI/Resources/Localizable.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: [String: Any]])
        let entry = try #require(strings["%lld others"], "The catalogue has the word for how many others")
        let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
        return try localizations.mapValues { localization in
            let variations = localization["variations"] as? [String: Any]
            let plural = try #require(variations?["plural"] as? [String: [String: Any]])
            return try plural.mapValues { form in
                let unit = form["stringUnit"] as? [String: Any]
                return try #require(unit?["value"] as? String)
            }
        }
    }

    /// Whether this build compiled the catalogue into the kit's bundle, or the release gate asks to check it anyway.
    static var stringsAreCompiled: Bool {
        ProcessInfo.processInfo.environment["NAMUSKIT_RELEASE_GATE"] == "1"
            || Bundle.module.path(forResource: "en", ofType: "lproj") != nil
    }

    @Test("How many others past a group's first four names has a form for one and for others, in every language")
    func othersHaveAFormForOneAndForOthers() throws {
        let forms = try Self.othersForms()
        #expect(Set(forms.keys) == ["en", "hi", "ta", "te"])
        #expect(forms["en"] == ["one": "%lld other", "other": "%lld others"])
        for (language, plural) in forms {
            #expect(Set(plural.keys) == ["one", "other"], "\(language)")
            for (category, value) in plural {
                #expect(value.components(separatedBy: "%lld").count == 2, "\(language), \(category): \(value)")
            }
        }
    }

    @Test(
        "A group one member past its first four names ends its title with 1 other",
        .enabled(if: stringsAreCompiled, "Only builds that compile String Catalogs ship the plural forms")
    )
    func oneOther() {
        var directory = TestDirectory()
        for (person, name) in [(Cast.ana, "Ana"), (Cast.ben, "Ben"), (Cast.cleo, "Cleo"), (Cast.dev, "Dev")] {
            directory.addContact(person, named: name)
        }
        let crew = Sample.group("crew")
        directory.groups[crew.id] = InboxGroup(members: [Cast.ana, Cast.ben, Cast.cleo, Cast.dev, Cast.eve])
        let title = ConversationTitle.title(of: crew, directory: directory, locale: Locale(identifier: "en_US"))
        #expect(title == "Ana, Ben, Cleo, Dev, and 1 other")
    }
}
