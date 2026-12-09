import Foundation
import Testing
@testable import NamusKitUI

/// The kit's own words: the String Catalog in Sources/NamusKitUI/Resources, read as source, and the strings a build
/// compiled from it.
struct StringCatalogTests {
    /// The words the kit's views look up: English is the key, except for the words in ``keyedWords``.
    static let kitWords: Set<String> = Set(keyedWords.keys).union([
        "Close", "More than %lld", "%lld+",
        // Text, prices and counts.
        "%@ off", "%lld percent off", "Free", "%@/%@", "%@ per %@", "Original price %@", "%@ %@", "(%@)", "Time left",
        "Less than a minute", "In stock", "Only %lld left", "Out of stock", "Not available here",
        // Marks and placeholders.
        "Identity verified", "Photo verified", "Phone verified", "Email verified", "Verified purchase",
        "Verified seller", "Shows what was checked", "Loading", "Couldn't load", "Hidden",
        // Timestamps that name days.
        "Today", "Yesterday", "last seen today at %@", "last seen yesterday at %@", "last seen %@ at %@",
        "last seen %@",
        // Distances.
        "%@ away", "Less than %@ away",
        // Rings and gestures.
        "In progress", "Move to top left", "Move to top right", "Move to bottom left", "Move to bottom right", "Confirm"
    ])

    /// Words whose English alone is ambiguous, such as "Read", also a verb, keyed by where they're used, with their
    /// English.
    static let keyedWords: [String: String] = [
        "delivery-status.pending": "Sending", "delivery-status.sent": "Sent",
        "delivery-status.delivered": "Delivered", "delivery-status.read": "Read", "delivery-status.failed": "Not sent"
    ]

    let catalog: StringCatalog

    init() throws {
        let packageRoot = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
        let url = packageRoot.appending(path: "Sources/NamusKitUI/Resources/Localizable.xcstrings")
        catalog = try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: url))
    }

    @Test("The catalog is in English and holds exactly the kit's words")
    func holdsTheKitsWords() {
        #expect(catalog.sourceLanguage == "en")
        #expect(Set(catalog.strings.keys) == Self.kitWords)
    }

    /// "Close" was in four languages and the badge's words in English only, so VoiceOver switched language
    /// mid-screen.
    @Test("Every word ships in the same languages")
    func sameLanguages() {
        let languages = Set(catalog.strings.values.flatMap(\.localizations.keys))
        #expect(languages.contains("en"))
        for (key, entry) in catalog.strings {
            #expect(Set(entry.localizations.keys) == languages, "\(key)")
        }
    }

    @Test("Every word tells translators where it appears")
    func comments() {
        for (key, entry) in catalog.strings {
            #expect(entry.comment?.isEmpty == false, "\(key)")
        }
    }

    @Test("Each word's English is its key, or, for a word ambiguous on its own, the English its key names")
    func englishIsTheKey() {
        for (key, entry) in catalog.strings {
            #expect(entry.localizations["en"]?.stringUnit.value == Self.keyedWords[key] ?? key, "\(key)")
        }
        // A keyed word's English is never a key of its own, which would give it two translations to drift apart.
        #expect(Set(Self.keyedWords.values).isDisjoint(with: catalog.strings.keys))
    }

    @Test("Translations keep the number placeholders")
    func placeholders() {
        for (key, entry) in catalog.strings {
            for (language, localization) in entry.localizations {
                let value = localization.stringUnit.value
                #expect(value.isEmpty == false, "\(key) in \(language)")
                let placeholders = value.components(separatedBy: "%lld").count - 1
                #expect(placeholders == key.components(separatedBy: "%lld").count - 1, "\(key) in \(language)")
            }
        }
    }

    @Test(
        "A built kit carries its translations",
        .enabled(
            if: Self.bundleHasCompiledStrings,
            "Only builds that compile String Catalogs (Xcode, SwiftPM's default build system) ship translations"
        )
    )
    func builtTranslations() throws {
        let path = try #require(Bundle.module.path(forResource: "hi", ofType: "lproj"))
        let hindi = try #require(Bundle(path: path))
        #expect(hindi.localizedString(forKey: "Close", value: nil, table: nil) == "बंद करें")
        // Words still awaiting a native speaker's review ship too.
        #expect(hindi.localizedString(forKey: "More than %lld", value: nil, table: nil) == "%lld से अधिक")
    }

    /// Whether the kit's bundle holds compiled strings rather than the raw catalog.
    static var bundleHasCompiledStrings: Bool {
        Bundle.module.path(forResource: "en", ofType: "lproj") != nil
    }
}

/// The parts of a String Catalog's JSON the tests read.
struct StringCatalog: Decodable {
    struct Entry: Decodable {
        var comment: String?
        var localizations: [String: Localization]
    }

    struct Localization: Decodable {
        var stringUnit: StringUnit
    }

    struct StringUnit: Decodable {
        var state: String
        var value: String
    }

    var sourceLanguage: String
    var strings: [String: Entry]
}
