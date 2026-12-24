import NamusKitModeration
import Testing

/// The language a catalogue's document is read in: the one it offers for the first of the person's languages it has
/// one for, looked up by dropping the tag's last parts, then by the parts it shares.
extension ReportCatalogueDocumentTests {
    @Test("The first of the person's languages the document offers is the one picked")
    func firstOfferedPreference() throws {
        #expect(try ReportCatalogue(document: Self.golden, languages: ["ta", "hi", "en"]) == Self.hindi())
        #expect(try ReportCatalogue(document: Self.golden, languages: ["en-IN", "hi"]) == Self.english())
    }

    @Test(
        "A language matches by its tag or its first part, whatever its case, and with an underscore for a hyphen",
        arguments: ["hi-IN", "HI", "hi_IN", "Hi-Deva-IN"]
    )
    func languageMatches(_ preferred: String) throws {
        #expect(try ReportCatalogue(document: Self.golden, languages: [preferred]) == Self.hindi())
    }

    @Test("With none of the person's languages offered, the document's first is picked", arguments: [[], ["ta"], [""]])
    func fallsBackToTheFirst(_ languages: [String]) throws {
        #expect(try ReportCatalogue(document: Self.golden, languages: languages) == Self.english())
    }

    @Test("A tag the document offers exactly is picked before one that shares only its first part")
    func exactBeforeNear() throws {
        let document = Self.document(languages: #"["pt-PT", "pt-BR"]"#, title: #"{"pt-PT": "PT", "pt-BR": "BR"}"#)
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["pt-BR"])) == "BR")
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["pt"])) == "PT")
    }

    @Test(
        "A tag the document doesn't offer is looked up by dropping its last parts, so its script is kept",
        arguments: [
            ("zh-Hans-CN", "Hans"), ("zh-Hant-TW", "Hant"), ("ZH_hans_sg", "Hans"), ("zh-Hans-CN-x-home", "Hans"),
            ("zh", "Hant")
        ]
    )
    func lookUpByDroppingParts(_ preferred: String, _ title: String) throws {
        let document = Self.document(
            languages: #"["en", "zh-Hant", "zh-Hans"]"#,
            title: #"{"en": "EN", "zh-Hant": "Hant", "zh-Hans": "Hans"}"#
        )
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: [preferred])) == title)
    }

    @Test("Failing that, the tag offered that shares the most of the person's first parts is picked")
    func mostSharedParts() throws {
        let document = Self.document(
            languages: #"["en", "zh-Hant-TW", "zh-Hans-SG"]"#,
            title: #"{"en": "EN", "zh-Hant-TW": "Hant", "zh-Hans-SG": "Hans"}"#
        )
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["zh-Hans-CN"])) == "Hans")
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["zh-HK"])) == "Hant")
    }

    @Test(
        "Failing a lookup, a tag offered in another script than the person's is passed over, for their next language",
        arguments: [
            (["zh-Hans-CN", "en"], "zh-Hant", "en"), (["sr-Latn-RS", "en"], "sr-Cyrl", "en"),
            (["zh-Hans-CN"], "zh-Hant", "en"), (["sr-Latn-RS", "en"], "sr-RS", "sr-RS"),
            (["sr-RS", "en"], "sr-Cyrl", "sr-Cyrl")
        ]
    )
    func nearMatchKeepsTheScript(_ preferred: [String], _ offered: String, _ picked: String) throws {
        let document = Self.document(
            languages: #"["en", "\#(offered)"]"#,
            title: #"{"en": "en", "\#(offered)": "\#(offered)"}"#
        )
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: preferred)) == picked)
    }

    @Test("Tags are matched ignoring the case of ASCII letters only, as every language's code does it")
    func asciiCaseOnly() throws {
        let document = Self.document(languages: #"["en", "ko"]"#, title: #"{"en": "EN", "ko": "KO"}"#)
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["KO"])) == "KO")
        // A Kelvin sign lowercases to an ASCII k in Unicode, but it isn't the letter K.
        #expect(try Self.firstTitle(ReportCatalogue(document: document, languages: ["\u{212A}O"])) == "EN")
    }
}
