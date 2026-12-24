import Foundation
import NamusKitListings
@testable import NamusKitListingsUI
import Testing

/// The kit's String Catalog, read from its file: every word the kit's code says is in it, with a comment for
/// translators, in every language NamusKitUI ships; each language keeps a word's arguments, and a word that holds a
/// count has a form for one and a form for others.
///
/// The catalogue was empty, so each of the kit's words read as its key's one English form in every language: a title
/// one letter short said "Use at least 1 characters" in Hindi, Tamil and Telugu too.
@Suite("The kit's String Catalog")
struct StringCatalogTests {
    /// The words the kit's code says, in `ListingWords.Standard`.
    static let keys: Set<String> = [
        // A listing's states.
        "Draft", "Under review", "Active", "Paused", "Sold", "Closed", "Expired", "Rejected", "Removed",
        // The owner's moves.
        "Publish", "Edit", "Pause", "Resume", "Mark as Sold", "Renew", "Appeal",
        // The fields every listing has.
        "Category", "Title", "Description", "Price", "Photos", "Location", "Details",
        // How often a saved search alerts.
        "Off", "As they come", "Daily", "Weekly",
        // A price's period.
        "Per hour", "Per day", "Per week", "Per month", "Per year",
        // A saved heart that couldn't change.
        "Your saved listings are full", "Couldn't save the listing", "Couldn't remove the listing from saved",
        // What's wrong with a field.
        "Required", "Use at least %lld characters", "Use at most %lld characters", "Enter %@ or more",
        "Enter %@ or less", "Use steps of %@", "Choose one of the options", "Choose at least %lld",
        "Choose at most %lld", "Choose a later date", "Choose an earlier date", "This doesn't fit here",
        "This doesn't apply to this category", "This can't change once the listing has been live",
        "This wasn't accepted",
        // The reasons to report a listing.
        "Scam or fraud", "Not allowed on the marketplace", "Offensive or inappropriate", "Wrong category",
        "No longer available", "Something else"
    ]

    /// The strings of the catalog at `path` from the package's root, by key.
    static func strings(at path: String) throws -> [String: [String: Any]] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitListingsUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: path)
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(catalog?["strings"] as? [String: [String: Any]])
    }

    /// The kit's own strings, by key.
    static func strings() throws -> [String: [String: Any]] {
        try strings(at: "Sources/NamusKitListingsUI/Resources/Localizable.xcstrings")
    }

    /// A word's localizations, by language.
    static func localizations(of entry: [String: Any]) -> [String: [String: Any]] {
        entry["localizations"] as? [String: [String: Any]] ?? [:]
    }

    /// What a word says in one language: its one form under "", or each plural form under its category.
    static func forms(of localization: [String: Any]) -> [String: String] {
        if let unit = localization["stringUnit"] as? [String: Any] {
            return ["": unit["value"] as? String ?? ""]
        }
        let plural = (localization["variations"] as? [String: Any])?["plural"] as? [String: [String: Any]] ?? [:]
        return plural.mapValues { ($0["stringUnit"] as? [String: Any])?["value"] as? String ?? "" }
    }

    /// How many times `placeholder` stands in `text`.
    static func count(of placeholder: String, in text: String) -> Int {
        text.components(separatedBy: placeholder).count - 1
    }

    /// Whether this build compiled the catalogue into the kit's bundle, or the release gate asks to check it anyway.
    static var stringsAreCompiled: Bool {
        ProcessInfo.processInfo.environment["NAMUSKIT_RELEASE_GATE"] == "1"
            || Bundle.module.path(forResource: "en", ofType: "lproj") != nil
    }

    @Test("Every word the kit says is in the catalog, with a comment, and nothing else is")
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
            .reduce(into: Set<String>()) { languages, entry in
                languages.formUnion(Self.localizations(of: entry).keys)
            }
        #expect(shipped.contains("en"))
        for (key, entry) in try Self.strings() {
            #expect(Set(Self.localizations(of: entry).keys) == shipped, "\(key)")
        }
    }

    @Test("Each word's English is its key, and a count's form for others is")
    func englishIsTheKey() throws {
        for (key, entry) in try Self.strings() {
            let english = try #require(Self.localizations(of: entry)["en"], "\(key) has no English")
            let forms = Self.forms(of: english)
            #expect((forms[""] ?? forms["other"]) == key, "\(key)")
        }
    }

    @Test("Every form in every language keeps its key's arguments")
    func arguments() throws {
        for (key, entry) in try Self.strings() {
            for (language, localization) in Self.localizations(of: entry) {
                let forms = Self.forms(of: localization)
                #expect(forms.isEmpty == false, "\(key) in \(language)")
                for (category, value) in forms {
                    #expect(value.isEmpty == false, "\(key) in \(language) \(category)")
                    for placeholder in ["%@", "%lld"] {
                        #expect(
                            Self.count(of: placeholder, in: value) == Self.count(of: placeholder, in: key),
                            "\(key) in \(language) \(category): \(value)"
                        )
                    }
                }
            }
        }
    }

    /// A problem's number of characters or of choices is a count: Tamil and Telugu say "1 character" and "5
    /// characters" with different nouns, and English does too.
    @Test("Every word that holds a count has a form for one and a form for others, in every language")
    func countsArePlural() throws {
        let strings = try Self.strings()
        let counts = Self.keys.filter { $0.contains("%lld") }
        #expect(counts.count == 4)
        for key in counts {
            let entry = try #require(strings[key], "\(key) is one of the kit's words")
            for (language, localization) in Self.localizations(of: entry) {
                #expect(Set(Self.forms(of: localization).keys) == ["one", "other"], "\(key) in \(language)")
            }
        }
    }

    @Test(
        "A built kit says a problem's count with the form for one and the form for others",
        .enabled(if: stringsAreCompiled, "Only builds that compile String Catalogs ship the plural forms")
    )
    func builtCounts() {
        func english(_ kind: ListingProblem.Kind) -> String {
            var resource = ListingWords.standard.problem(ListingProblem(.title, kind))
            resource.locale = Locale(identifier: "en_US")
            return String(localized: resource)
        }
        #expect(english(.tooShort(minimum: 1)) == "Use at least 1 character")
        #expect(english(.tooShort(minimum: 5)) == "Use at least 5 characters")
        #expect(english(.tooLong(maximum: 1)) == "Use at most 1 character")
        #expect(english(.tooLong(maximum: 5)) == "Use at most 5 characters")
    }
}
