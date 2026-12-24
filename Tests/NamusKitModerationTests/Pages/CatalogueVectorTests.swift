import Foundation
import NamusKitCoreTesting
@testable import NamusKitModeration
import Testing

/// The relay vectors' `catalogue` area: what the kit makes of a catalogue's document with the kit's default limits,
/// a person's languages and the reasons an app requires: refused, or read in the language picked, with the first and
/// grouped reasons for each kind of subject. So an operator's intake reads and checks the file it publishes as the
/// devices do, and offers the same reasons for each kind.
///
/// Each sample says whether the format and the catalogue's rules take it, decided apart from the kit; the area's file
/// holds what the kit makes of it.
struct CatalogueVectorTests {
    typealias Document = ReportCatalogueDocumentTests

    /// A document, the person's languages, the reasons the app requires, and whether the rules take it.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let document: String
        var languages: [String] = []
        var required: [String] = []
        let isValid: Bool

        var testDescription: String { name }
    }

    static let samples = golden + languages + broken + wrongFields + rules + limits

    static let golden = [
        Sample(name: "golden-english", document: Document.goldenText, languages: ["en"], isValid: true),
        Sample(name: "golden-hindi", document: Document.goldenText, languages: ["hi"], isValid: true),
        Sample(name: "golden-no-languages-takes-the-first", document: Document.goldenText, isValid: true),
        Sample(
            name: "golden-requires-a-reason-it-has",
            document: Document.goldenText,
            required: ["scam"],
            isValid: true
        ),
        Sample(
            name: "golden-lacks-a-required-reason",
            document: Document.goldenText,
            required: ["impersonation"],
            isValid: false
        ),
        Sample(
            name: "golden-newer-format",
            document: Document.goldenText(replacing: #""v": 1,"#, with: #""v": 2,"#),
            isValid: false
        ),
        Sample(name: "unknown-fields-ignored", document: unknownFields, isValid: true)
    ]

    static let languages = [
        Sample(name: "language-by-region", document: Document.goldenText, languages: ["hi-IN"], isValid: true),
        Sample(name: "language-ignoring-case", document: Document.goldenText, languages: ["HI"], isValid: true),
        Sample(name: "language-underscore", document: Document.goldenText, languages: ["hi_IN"], isValid: true),
        Sample(
            name: "language-first-offered-preference",
            document: Document.goldenText,
            languages: ["ta", "hi", "en"],
            isValid: true
        ),
        Sample(
            name: "language-none-offered-takes-the-first",
            document: Document.goldenText,
            languages: ["ta"],
            isValid: true
        ),
        Sample(name: "language-exact-tag-before-near", document: portuguese, languages: ["pt-BR"], isValid: true),
        Sample(name: "language-near-by-first-part", document: portuguese, languages: ["pt"], isValid: true),
        Sample(name: "language-script-kept", document: chinese, languages: ["zh-Hans-CN"], isValid: true),
        Sample(name: "language-script-kept-other", document: chinese, languages: ["zh-Hant-TW"], isValid: true),
        Sample(
            name: "language-private-use-dropped",
            document: chinese,
            languages: ["zh-Hans-CN-x-home"],
            isValid: true
        ),
        Sample(
            name: "language-most-shared-parts",
            document: chineseWithRegions,
            languages: ["zh-Hans-CN"],
            isValid: true
        ),
        Sample(
            name: "language-near-keeps-the-script",
            document: traditionalChinese,
            languages: ["zh-Hans-CN", "en"],
            isValid: true
        ),
        Sample(name: "language-ascii-case-only", document: korean, languages: ["\u{212A}O"], isValid: true)
    ]

    static let broken = ReportCatalogueDocumentTests.Broken.allCases.map { broken in
        Sample(name: "broken-\(words(broken))", document: broken.text, isValid: false)
    }

    static let wrongFields = ReportCatalogueDocumentTests.WrongField.allCases.map { field in
        Sample(
            name: "wrong-\(words(field))",
            document: Document.goldenText(replacing: field.original, with: field.replacement),
            isValid: false
        )
    }

    /// A reason's fields the rules' documents start from.
    static let spam = #""id": "spam", "title": {"en": "Spam"}, "subjects": ["item"]"#

    static let rules = [
        Sample(name: "rule-repeated-reason", document: one("{\(spam)}", twice: true), isValid: false),
        Sample(
            name: "rule-clock-not-in-the-catalogue",
            document: one(#"{\#(spam), "clockID": "missing"}"#),
            isValid: false
        ),
        Sample(
            name: "rule-pinned-reason-in-a-group",
            document: one(#"{\#(spam), "isPinned": true, "group": {"en": "Other"}}"#),
            isValid: false
        ),
        Sample(
            name: "rule-anonymous-reason-asks-for-contact",
            document: one(#"{\#(spam), "isAnonymous": true, "asks": ["contact"]}"#),
            isValid: false
        ),
        Sample(
            name: "rule-blank-title",
            document: one(#"{"id": "spam", "title": {"en": " \n "}, "subjects": ["item"]}"#),
            isValid: false
        ),
        Sample(
            name: "rule-clock-promises-no-time",
            document: one(#"{\#(spam), "clockID": "now"}"#, clocks: #"[{"id": "now", "acknowledgeWithin": 0}]"#),
            isValid: false
        ),
        Sample(
            name: "rule-repeated-clock",
            document: one("{\(spam)}", clocks: #"[{"id": "a"}, {"id": "a"}]"#),
            isValid: false
        ),
        Sample(
            name: "rule-blank-contact-title",
            document: one("{\(spam)}", contact: #"{"title": {"en": "  "}}"#),
            isValid: false
        ),
        Sample(
            name: "rule-reason-for-no-kind",
            document: one(#"{"id": "spam", "title": {"en": "Spam"}, "subjects": []}"#),
            isValid: true
        )
    ]

    static let limits = [
        Sample(name: "limit-64-reasons", document: many(64), isValid: true),
        Sample(name: "limit-65-reasons", document: many(65), isValid: false),
        Sample(name: "limit-title-of-120-joined-emoji", document: titled(SampleText.joinedEmoji, 120), isValid: true),
        Sample(name: "limit-title-of-121-letters", document: titled("a", 121), isValid: false),
        Sample(name: "limit-16-clocks", document: clocked(16), isValid: true),
        Sample(name: "limit-17-clocks", document: clocked(17), isValid: false),
        Sample(
            name: "limit-summary-of-400-joined-emoji",
            document: summarised(SampleText.joinedEmoji, 400),
            isValid: true
        ),
        Sample(name: "limit-summary-of-401-letters", document: summarised("a", 401), isValid: false),
        Sample(
            name: "limit-contact-field-of-254-joined-emoji",
            document: one("{\(spam)}", contact: contact(SampleText.joinedEmoji, 254)),
            isValid: true
        ),
        Sample(
            name: "limit-contact-field-of-255-letters",
            document: one("{\(spam)}", contact: contact("a", 255)),
            isValid: false
        )
    ]

    @Test("Each document is taken or refused as the format and the catalogue's rules say", arguments: samples)
    func outcome(_ sample: Sample) {
        #expect((Self.read(sample) != nil) == sample.isValid)
    }

    @Test func theCatalogueAreaIsWhatTheKitMakes() throws {
        let cases = Self.samples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: Input(document: sample.document, languages: sample.languages, required: sample.required),
                expect: Self.expect(sample)
            )
        }
        try RelayVectors.check(area: "catalogue", cases)
    }

    // MARK: What the kit makes

    /// The catalogue `sample`'s document reads as, with the language picked; nil when it's refused.
    static func read(_ sample: Sample) -> (catalogue: ReportCatalogue, language: String)? {
        let document = Data(sample.document.utf8)
        let required = Set(sample.required.compactMap(ReportCatalogue.Reason.ID.init(rawValue:)))
        guard let catalogue = try? ReportCatalogue(
                  document: document,
                  languages: sample.languages,
                  requiring: required
              ),
              let language = try? CatalogueDocument(document, preferring: sample.languages).language
        else { return nil }
        return (catalogue, language)
    }

    static func expect(_ sample: Sample) -> Expect {
        guard let read = read(sample) else { return Expect(error: "invalidCatalogue") }
        let kinds = ReportSubject.Kind.allCases.map { kind in
            let (first, groups) = read.catalogue.reasons(for: kind)
            return (kind.rawValue, Listing(
                first: first.map(Entry.init),
                groups: groups.map { GroupListing(title: $0.title, reasons: $0.reasons.map(Entry.init)) }
            ))
        }
        return Expect(language: read.language, kinds: Dictionary(uniqueKeysWithValues: kinds))
    }
}

// MARK: - Fixtures

/// The documents the samples read, and the helpers that write them.
extension CatalogueVectorTests {
    /// A case's name in lowercase words joined by hyphens, from its camel-case Swift name.
    static func words(_ value: some Any) -> String {
        String(describing: value).reduce(into: "") { name, character in
            if character.isUppercase {
                name += "-" + character.lowercased()
            } else {
                name.append(character)
            }
        }
    }

    static let unknownFields = """
    {"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en"], "later": {"anything": [1, 2]},
     "reasons": [{"id": "spam", "title": {"en": "Spam", "fr": 7}, "subjects": ["item"], "colour": "red"}],
     "clocks": [{"id": "standard", "acknowledgeWithin": 60, "escalateWithin": 120}],
     "contact": {"title": {"en": "Help"}, "hours": "always"}}
    """

    static let portuguese = """
    {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["pt-PT", "pt-BR"],
     "reasons": [{"id": "spam", "title": {"pt-PT": "PT", "pt-BR": "BR"}, "subjects": ["item"]}]}
    """

    static let chinese = """
    {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en", "zh-Hant", "zh-Hans"],
     "reasons": [{"id": "spam", "title": {"en": "EN", "zh-Hant": "Hant", "zh-Hans": "Hans"}, "subjects": ["item"]}]}
    """

    /// Traditional Chinese only, which a person reading Simplified never gets by sharing the first part.
    static let traditionalChinese = """
    {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en", "zh-Hant"],
     "reasons": [{"id": "spam", "title": {"en": "EN", "zh-Hant": "Hant"}, "subjects": ["item"]}]}
    """

    /// A Kelvin sign lowercases to an ASCII k in Unicode, but it isn't the letter K.
    static let korean = """
    {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en", "ko"],
     "reasons": [{"id": "spam", "title": {"en": "EN", "ko": "KO"}, "subjects": ["item"]}]}
    """

    static let chineseWithRegions = """
    {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en", "zh-Hant-TW", "zh-Hans-SG"],
     "reasons": [{"id": "spam", "title": {"en": "EN", "zh-Hant-TW": "Hant", "zh-Hans-SG": "Hans"},
                  "subjects": ["item"]}]}
    """

    /// A document in English holding `reason`, twice when `twice`, `clocks`, and `contact` when there's one.
    static func one(_ reason: String, twice: Bool = false, clocks: String = "[]", contact: String? = nil) -> String {
        let contactField = contact.map { #", "contact": \#($0)"# } ?? ""
        return """
        {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en"],
         "reasons": [\(twice ? reason + ", " + reason : reason)], "clocks": \(clocks)\(contactField)}
        """
    }

    /// A document in English with one reason, its title `count` of `piece`.
    static func titled(_ piece: String, _ count: Int) -> String {
        one(#"{"id": "spam", "title": {"en": "\#(String(repeating: piece, count: count))"}, "subjects": ["item"]}"#)
    }

    /// A document in English with one reason, its summary `count` of `piece`.
    static func summarised(_ piece: String, _ count: Int) -> String {
        one(#"{\#(spam), "summary": {"en": "\#(String(repeating: piece, count: count))"}}"#)
    }

    /// A document in English with one reason and `count` clocks, which it doesn't name.
    static func clocked(_ count: Int) -> String {
        one("{\(spam)}", clocks: "[" + (1...count).map { #"{"id": "clock-\#($0)"}"# }.joined(separator: ", ") + "]")
    }

    /// A contact whose email field is `count` of `piece`.
    static func contact(_ piece: String, _ count: Int) -> String {
        #"{"title": {"en": "Help"}, "email": "\#(String(repeating: piece, count: count))"}"#
    }

    /// A document in English holding `count` reasons, for every kind.
    static func many(_ count: Int) -> String {
        let reasons = (1...count).map { #"{"id": "reason-\#($0)", "title": {"en": "Reason \#($0)"}, "#
            + #""subjects": ["person", "item", "message", "media"]}"# }
        return """
        {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en"],
         "reasons": [\(reasons.joined(separator: ", "))]}
        """
    }
}

extension CatalogueVectorTests {
    /// A case's input: the document as its text, the person's languages, and the reasons the app requires.
    struct Input: Encodable, Sendable {
        let document: String
        let languages: [String]
        let required: [String]
    }

    /// What the kit makes: the error, or the language picked and the reasons listed for each kind of subject.
    struct Expect: Encodable, Sendable {
        var error: String?
        var language: String?
        var kinds: [String: Listing]?
    }

    /// The reasons for one kind of subject, as an app lists them.
    struct Listing: Encodable, Sendable {
        let first: [Entry]
        let groups: [GroupListing]
    }

    /// A group of reasons listed after the first list, under its title.
    struct GroupListing: Encodable, Sendable {
        let title: String
        let reasons: [Entry]
    }

    /// One reason, by its identifier and its words in the language picked.
    struct Entry: Encodable, Sendable {
        let id: String
        let title: String
        let summary: String?

        init(_ reason: ReportCatalogue.Reason) {
            id = reason.id.rawValue
            title = reason.title
            summary = reason.summary
        }
    }
}
