import Foundation
import Testing

/// The spellings the second review of the Hindi, Tamil and Telugu words settled for every kit's catalogue, so a word
/// translated later keeps them: one screen spelled the same ending two ways, and Tamil wrote a case ending apart from
/// the name or number it belongs to, where Tamil writes it joined, as in "₹599-இலிருந்து".
///
/// It reads each kit's String Catalog under Sources by path, as StringCatalogTests reads NamusKitUI's.
struct TranslationConventionTests {
    /// One settled spelling: in `language`, no form of any word has what `pattern` finds.
    struct Convention: Sendable, CustomTestStringConvertible {
        /// What the review settled, as the test names it.
        let testDescription: String
        /// The language whose forms it reads, such as "hi".
        let language: String
        /// What the review settled against, as a regular expression's source.
        let pattern: String
        /// A form the review changed, which `pattern` must find, so a pattern that stopped matching can't pass.
        let changed: String
        /// The form it became, which `pattern` must not find.
        let settled: String

        /// `pattern`, compiled to match Unicode scalars, not characters: Telugu's ళ్ళీ is one character, so ళ్ళ alone
        /// never matched a character of it.
        var expression: Regex<AnyRegexOutput> {
            get throws { try Regex(pattern).matchingSemantics(.unicodeScalar) }
        }
    }

    static let conventions = [
        // Hindi writes the polite imperative's ending, and a plural's, with a chandrabindu: हटाएँ, दिखाएँ.
        Convention(
            testDescription: "Hindi writes the ending एँ with a chandrabindu",
            language: "hi",
            pattern: #"एं(?=$|[\s।?!,.…])"#,
            changed: "रिकॉर्डिंग हटाएं",
            settled: "रिकॉर्डिंग हटाएँ"
        ),
        // Tamil joins a case ending to the placeholder before it with a hyphen: "%@-ஐ அழி", never "%@ ஐ அழி". The
        // endings are those the review moved; இன் and இல் only as whole words, never இன்று ("today") or இல்லை ("no").
        Convention(
            testDescription: "Tamil joins a case ending to its placeholder with a hyphen",
            language: "ta",
            pattern: #"%(?:[0-9]+\$)?(?:@|lld) (?:ஐ|க்கு|இலிருந்து|இன்(?=\s|$)|இல்(?=\s|$))"#,
            changed: "%@ ஐ அழி",
            settled: "%@-ஐ அழி"
        ),
        // Telugu writes ళ్ల, not ళ్ళ: మళ్లీ.
        Convention(
            testDescription: "Telugu writes ళ్ల",
            language: "te",
            pattern: "ళ్ళ",
            changed: "ఇప్పుడు మళ్ళీ ప్రయత్నించండి",
            settled: "ఇప్పుడు మళ్లీ ప్రయత్నించండి"
        ),
        // Telugu writes వెనక్కి, as Withdraw does, not వెనక్కు.
        Convention(
            testDescription: "Telugu writes వెనక్కి",
            language: "te",
            pattern: "వెనక్కు",
            changed: "వెనక్కు జరపండి",
            settled: "వెనక్కి జరపండి"
        )
    ]

    /// The kits on hold, whose code and catalogue stay as they are until the hold lifts: what they break of a
    /// convention is a known issue until then, when their settled forms go in and they leave this list.
    static let onHold: Set<String> = ["NamusKitRenderer"]

    /// Each kit's String Catalog under the package's Sources folder, by the kit's folder name.
    static func catalogs() throws -> [String: StringCatalog] {
        let sources = KitSources.root.deletingLastPathComponent()
        let kits = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
        var catalogs: [String: StringCatalog] = [:]
        for kit in kits {
            let url = kit.appending(path: "Resources/Localizable.xcstrings")
            guard FileManager.default.fileExists(atPath: url.path()) else { continue }
            catalogs[kit.lastPathComponent] = try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: url))
        }
        return catalogs
    }

    @Test("Each convention finds the form the review changed, and not the one it settled", arguments: conventions)
    func conventionFindsWhatItSettled(_ convention: Convention) throws {
        let expression = try convention.expression
        #expect(convention.changed.contains(expression))
        #expect(!convention.settled.contains(expression))
    }

    @Test("Every kit's words keep the spellings the review settled", arguments: conventions)
    func catalogsKeepTheSpelling(_ convention: Convention) throws {
        let catalogs = try Self.catalogs()
        #expect(catalogs["NamusKitUI"] != nil, "the kit's own catalogue is read")
        let expression = try convention.expression
        for (kit, catalog) in catalogs {
            for (key, entry) in catalog.strings {
                guard let localization = entry.localizations[convention.language] else { continue }
                for (form, unit) in localization.forms where unit.value.contains(expression) {
                    let finding = "\(kit): \(key) in \(convention.language), \(form): \(unit.value)"
                    if Self.onHold.contains(kit) {
                        withKnownIssue("\(kit) is on hold", isIntermittent: true) {
                            Issue.record(Comment(rawValue: finding))
                        }
                    } else {
                        Issue.record(Comment(rawValue: finding))
                    }
                }
            }
        }
    }
}
