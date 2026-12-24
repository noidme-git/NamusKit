import Foundation
import Testing
@testable import NamusKitUI

/// The kit's own words: the String Catalog in Sources/NamusKitUI/Resources, read as source, and the strings a build
/// compiled from it. The words it holds, ``kitWords`` and ``keyedWords``, are listed in StringCatalogTests+Words.swift.
struct StringCatalogTests {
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
    func englishIsTheKey() throws {
        for (key, entry) in catalog.strings {
            let english = try #require(entry.localizations["en"], "\(key)")
            #expect(english.sourceForm?.value == Self.keyedWords[key] ?? key, "\(key)")
        }
        // A keyed word's English is never a key of its own, which would give it two translations to drift apart.
        #expect(Set(Self.keyedWords.values).isDisjoint(with: catalog.strings.keys))
    }

    /// The words with two numbers whose first is a count, part of the total the second is: a language's words may
    /// agree with the count, as Telugu's verb does with "1 of 5 left", and English's with "1 of 9 matches".
    static let countsOfTotals: Set<String> = ["%lld of %lld left", "%lld of %lld digits entered", "%lld of %lld match"]

    /// "Only %lld left" was one string, so Hindi, Tamil and Telugu said "1" with the verb for many; so did Telugu's
    /// "1 of 5 left", "1 of 6 digits entered" in Hindi, Tamil and Telugu, and "1 of 9 match" in all four languages.
    ///
    /// A word with one number has a form for one and for others. A count with its total, ``countsOfTotals``, varies by
    /// the plural of its first number, through a substitution, since the String Catalog compiler must be told which
    /// number to follow. A position and a total, such as "%lld of %lld" or "Step %lld of %lld", count nothing a noun
    /// agrees with: each is one string.
    @Test("Every word that holds a count has a form for one and a form for others, in every language")
    func countsArePlural() throws {
        for (key, entry) in catalog.strings where StringPlaceholderTests.numberCount(in: key) == 1 {
            for (language, localization) in entry.localizations {
                #expect(localization.stringUnit == nil, "\(key) in \(language) has a form for every count")
                #expect(Set(localization.plural?.keys ?? [:].keys) == ["one", "other"], "\(key) in \(language)")
            }
        }
        for key in Self.countsOfTotals {
            let entry = try #require(catalog.strings[key], "\(key) is one of the kit's words")
            for (language, localization) in entry.localizations {
                let substitutions = localization.substitutions ?? [:]
                #expect(substitutions.count == 1, "\(key) in \(language) varies one number")
                let count = try #require(substitutions.values.first, "\(key) in \(language)")
                #expect(count.argNum == 1, "\(key) in \(language) follows the count, its first number")
                #expect(count.formatSpecifier == "lld", "\(key) in \(language)")
                #expect(Set(count.variations.plural?.keys ?? [:].keys) == ["one", "other"], "\(key) in \(language)")
            }
        }
    }

    @Test(
        "A built kit carries its translations",
        .enabled(
            if: BuiltStrings.areChecked,
            "Only builds that compile String Catalogs (Xcode, SwiftPM's default build system) ship translations"
        )
    )
    func builtTranslations() throws {
        let path = try #require(
            Bundle.module.path(forResource: "hi", ofType: "lproj"),
            "The release gate builds with a build system that compiles String Catalogs; this one didn't"
        )
        let hindi = try #require(Bundle(path: path))
        #expect(hindi.localizedString(forKey: "Close", value: nil, table: nil) == "बंद करें")
        // Words still awaiting a native speaker's review ship too; the release gate stops a tag until they're reviewed.
        #expect(hindi.localizedString(forKey: "In progress", value: nil, table: nil) == "जारी है")
    }
}
