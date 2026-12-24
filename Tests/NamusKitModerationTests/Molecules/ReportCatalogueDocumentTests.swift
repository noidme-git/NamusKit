import Foundation
import NamusKitModeration
import Testing

/// The catalogue's one written format: read strictly, its words picked in the person's language, checked against its
/// rules, and written back.
struct ReportCatalogueDocumentTests {
    typealias Reason = ReportCatalogue.Reason

    // MARK: Reading

    @Test("A document reads as its catalogue, in the language the person prefers")
    func readsInTheirLanguage() throws {
        #expect(try ReportCatalogue(document: Self.golden, languages: ["en"]) == Self.english())
        #expect(try ReportCatalogue(document: Self.golden, languages: ["hi"]) == Self.hindi())
    }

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

    @Test("Words missing in the picked language are given in the document's first")
    func missingWordsFallBack() throws {
        let catalogue = try ReportCatalogue(document: Self.golden, languages: ["hi"])
        let scam = try #require(catalogue.reasons.first { $0.id.rawValue == "scam" })
        #expect(scam.summary == "Asking for money or details under false pretences")
    }

    @Test("Fields the format doesn't know are ignored, at every level")
    func unknownFields() throws {
        let document = Data("""
        {"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en"], "later": {"anything": [1, 2]},
         "reasons": [{"id": "spam", "title": {"en": "Spam", "fr": 7}, "subjects": ["item"], "colour": "red"}],
         "clocks": [{"id": "standard", "acknowledgeWithin": 60, "escalateWithin": 120}],
         "contact": {"title": {"en": "Help"}, "hours": "always"}}
        """.utf8)
        let catalogue = try ReportCatalogue(document: document, languages: [])
        let expected = ReportCatalogue(
            version: 3,
            issuedDate: Date(timeIntervalSince1970: 1_800_000_000),
            reasons: [Reason(id: try Self.reasonID("spam"), title: "Spam", subjects: [.item])],
            clocks: [ResponseClock(id: try Self.clockID("standard"), acknowledgeWithin: .seconds(60))],
            contact: ReportCatalogue.Contact(title: "Help")
        )
        #expect(catalogue == expected)
    }

    // MARK: Refusing

    @Test("A newer format is refused, so an older device keeps its last good copy", arguments: ["2", "10"])
    func newerFormat(_ version: String) {
        let document = Self.golden(replacing: #""v": 1,"#, with: #""v": \#(version),"#)
        #expect(throws: ModerationError.invalidCatalogue) { try ReportCatalogue(document: document, languages: []) }
    }

    @Test("Text that isn't one JSON document, or repeats a key, is refused", arguments: Broken.allCases)
    func brokenJSON(_ broken: Broken) {
        #expect(throws: ModerationError.invalidCatalogue) {
            try ReportCatalogue(document: Data(broken.text.utf8), languages: [])
        }
    }

    @Test("A field the format knows that holds the wrong kind of value is refused", arguments: WrongField.allCases)
    func wrongField(_ field: WrongField) {
        let document = Self.golden(replacing: field.original, with: field.replacement)
        #expect(throws: ModerationError.invalidCatalogue) { try ReportCatalogue(document: document, languages: []) }
    }

    @Test("A catalogue that breaks its rules, or lacks a reason the app requires, is refused as it's read")
    func checkedAsRead() throws {
        let pinnedInGroup = Self.golden(
            replacing: #""isPinned": true"#,
            with: #""isPinned": true, "group": {"en": "G"}"#
        )
        #expect(throws: ModerationError.invalidCatalogue) {
            try ReportCatalogue(document: pinnedInGroup, languages: [])
        }
        #expect(throws: ModerationError.invalidCatalogue) {
            try ReportCatalogue(document: Self.golden, languages: [], requiring: [try Self.reasonID("impersonation")])
        }
        #expect(try ReportCatalogue(document: Self.golden, languages: [], requiring: [try Self.reasonID("scam")])
            == Self.english())
    }

    @Test("The limits the app sets are the ones the document is checked against")
    func appLimits() throws {
        #expect(throws: ModerationError.invalidCatalogue) {
            try ReportCatalogue(document: Self.golden, languages: [], limits: ReportCatalogue.Limits(maximumReasons: 3))
        }
        let tight = ReportCatalogue.Limits(maximumReasons: 4, maximumClocks: 2)
        #expect(try ReportCatalogue(document: Self.golden, languages: [], limits: tight) == Self.english())
    }

    // MARK: Writing

    @Test("A catalogue is written as canonical JSON, its words under the language given")
    func writesCanonically() throws {
        let written = try Self.english().document(language: "en")
        #expect(try #require(String(bytes: written, encoding: .utf8)) == Self.goldenEnglishCanonical)
    }

    @Test("A written document reads back as the catalogue it came from", arguments: ["en", "hi"])
    func roundTrip(_ language: String) throws {
        let catalogue = language == "en" ? try Self.english() : try Self.hindi()
        let written = try catalogue.document(language: language)
        #expect(try ReportCatalogue(document: written, languages: [language]) == catalogue)
    }

    @Test("A catalogue the format can't carry, or an empty language, isn't written")
    func unwritable() throws {
        var catalogue = try Self.english()
        #expect(throws: ModerationError.invalidCatalogue) { try catalogue.document(language: "") }
        catalogue.version = 1 << 53
        #expect(throws: ModerationError.invalidCatalogue) { try catalogue.document(language: "en") }
    }
}

extension ReportCatalogueDocumentTests {
    // MARK: Broken documents

    enum Broken: CaseIterable, Sendable {
        case truncated, trailingComma, twoDocuments, repeatedKey, repeatedKeyInAText, notAnObject, empty

        var text: String {
            switch self {
            case .truncated: #"{"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en"], "reasons": ["#
            case .trailingComma: #"{"v": 1, "version": 3, "issuedDate": 1, "languages": ["en"], "reasons": [],}"#
            case .twoDocuments: #"{"v": 1, "version": 3, "issuedDate": 1, "languages": ["en"], "reasons": []} {}"#
            case .repeatedKey: #"{"v": 1, "v": 1, "version": 3, "issuedDate": 1, "languages": ["en"], "reasons": []}"#
            case .repeatedKeyInAText:
                #"{"v": 1, "version": 3, "issuedDate": 1, "languages": ["en"], "#
                    + #""reasons": [{"id": "a", "title": {"en": "A", "en": "B"}, "subjects": ["item"]}]}"#
            case .notAnObject: #"[{"v": 1}]"#
            case .empty: ""
            }
        }
    }

    /// One known field of the golden document given a value of the wrong kind.
    enum WrongField: CaseIterable, Sendable {
        case noFormat, formatAsText, fractionalFormat, olderFormat, noVersion, fractionalVersion, dateAsText,
             noLanguages, emptyLanguages, repeatedLanguage, titleAsText, titleWithoutTheFirstLanguage,
             titleWordAsNumber, unknownSubjectKind, unknownAsk, flagAsText, nullSummary, extrasWithNumber,
             relativeLink, longIdentifier, emptyIdentifier, clockAsText, clockFraction

        var original: String {
            switch self {
            case .noFormat, .formatAsText, .fractionalFormat, .olderFormat: #""v": 1,"#
            case .noVersion, .fractionalVersion: #""version": 3,"#
            case .dateAsText: #""issuedDate": 1800000000"#
            case .noLanguages, .emptyLanguages, .repeatedLanguage: #""languages": ["en", "hi"],"#
            case .titleAsText, .titleWithoutTheFirstLanguage, .titleWordAsNumber:
                #""title": {"en": "Scam or fraud", "hi": "धोखाधड़ी"}"#
            case .unknownSubjectKind: #""subjects": ["item", "message"]"#
            case .unknownAsk: #""asks": ["links", "evidence"]"#
            case .flagAsText: #""requiresDetails": true, "isAnonymous": true"#
            case .nullSummary: #""summary": {"en": "Asking for money or details under false pretences"}"#
            case .extrasWithNumber: #""extras": {"category": "rights"}"#
            case .relativeLink: #""appealRoute": "https://example.org/appeals""#
            case .longIdentifier, .emptyIdentifier: #""id": "scam""#
            case .clockAsText, .clockFraction: #""acknowledgeWithin": 3600"#
            }
        }

        var replacement: String {
            switch self {
            case .noFormat: ""
            case .formatAsText: #""v": "1","#
            case .fractionalFormat: #""v": 1.5,"#
            case .olderFormat: #""v": 0,"#
            case .noVersion: ""
            case .fractionalVersion: #""version": 3.5,"#
            case .dateAsText: #""issuedDate": "2027-01-15""#
            case .noLanguages: ""
            case .emptyLanguages: #""languages": [],"#
            case .repeatedLanguage: #""languages": ["en", "hi", "EN"],"#
            case .titleAsText: #""title": "Scam or fraud""#
            case .titleWithoutTheFirstLanguage: #""title": {"hi": "धोखाधड़ी"}"#
            case .titleWordAsNumber: #""title": {"en": "Scam or fraud", "hi": 7}"#
            case .unknownSubjectKind: #""subjects": ["item", "video"]"#
            case .unknownAsk: #""asks": ["links", "photo"]"#
            case .flagAsText: #""requiresDetails": "yes", "isAnonymous": true"#
            case .nullSummary: #""summary": null"#
            case .extrasWithNumber: #""extras": {"category": 7}"#
            case .relativeLink: #""appealRoute": "appeals""#
            case .longIdentifier: #""id": "\#(String(repeating: "a", count: 129))""#
            case .emptyIdentifier: #""id": """#
            case .clockAsText: #""acknowledgeWithin": "3600""#
            case .clockFraction: #""acknowledgeWithin": 3600.5"#
            }
        }
    }

    // MARK: Fixtures

    /// A catalogue in two languages, as an operator would publish it.
    static let golden = Data(goldenText.utf8)

    static let goldenText = """
    {
      "v": 1,
      "version": 3,
      "issuedDate": 1800000000,
      "languages": ["en", "hi"],
      "reasons": [
        {
          "id": "child-safety",
          "title": {"en": "A child is at risk", "hi": "किसी बच्चे को खतरा है"},
          "subjects": ["person", "item", "message", "media"],
          "clockID": "urgent",
          "requiresDetails": true,
          "isPinned": true
        },
        {
          "id": "scam",
          "title": {"en": "Scam or fraud", "hi": "धोखाधड़ी"},
          "summary": {"en": "Asking for money or details under false pretences"},
          "subjects": ["item", "message"],
          "clockID": "standard",
          "asks": ["links", "evidence"]
        },
        {
          "id": "copyright",
          "title": {"en": "Someone else's work", "hi": "किसी और का काम"},
          "subjects": ["item", "media"],
          "clockID": "standard",
          "asks": ["onBehalf", "contact"],
          "group": {"en": "Rights", "hi": "अधिकार"},
          "extras": {"category": "rights"}
        },
        {
          "id": "other",
          "title": {"en": "Something else", "hi": "कुछ और"},
          "subjects": ["person", "item", "message", "media"],
          "requiresDetails": true, "isAnonymous": true
        }
      ],
      "clocks": [
        {"id": "urgent", "acknowledgeWithin": 3600, "resolveWithin": 86400},
        {"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}
      ],
      "contact": {
        "title": {"en": "Complaints officer", "hi": "शिकायत अधिकारी"},
        "name": "Complaints desk",
        "email": "complaints@example.com",
        "url": "https://example.com/complaints"
      },
      "appealRoute": "https://example.org/appeals"
    }
    """

    /// The English catalogue's canonical document, written out with Python's `json.dumps(sort_keys=True,
    /// separators=(",", ":"), ensure_ascii=False)` from the format, apart from the kit.
    static let goldenEnglishCanonical = [
        #"{"appealRoute":"https://example.org/appeals","#,
        #""clocks":[{"acknowledgeWithin":3600,"id":"urgent","resolveWithin":86400},"#,
        #"{"acknowledgeWithin":86400,"id":"standard","resolveWithin":1296000}],"#,
        #""contact":{"email":"complaints@example.com","name":"Complaints desk","title":{"en":"Complaints officer"},"#,
        #""url":"https://example.com/complaints"},"issuedDate":1800000000,"languages":["en"],"#,
        #""reasons":[{"clockID":"urgent","id":"child-safety","isPinned":true,"requiresDetails":true,"#,
        #""subjects":["person","item","message","media"],"title":{"en":"A child is at risk"}},"#,
        #"{"asks":["links","evidence"],"clockID":"standard","id":"scam","subjects":["item","message"],"#,
        #""summary":{"en":"Asking for money or details under false pretences"},"title":{"en":"Scam or fraud"}},"#,
        #"{"asks":["onBehalf","contact"],"clockID":"standard","extras":{"category":"rights"},"group":{"en":"Rights"},"#,
        #""id":"copyright","subjects":["item","media"],"title":{"en":"Someone else's work"}},"#,
        #"{"id":"other","isAnonymous":true,"requiresDetails":true,"subjects":["person","item","message","media"],"#,
        #""title":{"en":"Something else"}}],"v":1,"version":3}"#
    ].joined()

    /// The golden document with `original` replaced by `replacement`, which must be in it.
    static func golden(replacing original: String, with replacement: String) -> Data {
        Data(goldenText(replacing: original, with: replacement).utf8)
    }

    /// The golden document's text with `original` replaced by `replacement`, which must be in it.
    static func goldenText(replacing original: String, with replacement: String) -> String {
        precondition(goldenText.contains(original), "the golden document holds no \(original)")
        return goldenText.replacingOccurrences(of: original, with: replacement)
    }

    /// A one-reason document offering `languages`, its reason's title `title`.
    static func document(languages: String, title: String) -> Data {
        Data(#"""
        {"v": 1, "version": 1, "issuedDate": 1800000000, "languages": \#(languages),
         "reasons": [{"id": "spam", "title": \#(title), "subjects": ["item"]}]}
        """#.utf8)
    }

    static func firstTitle(_ catalogue: ReportCatalogue) -> String? {
        catalogue.reasons.first?.title
    }

    static func english() throws -> ReportCatalogue {
        try catalogue(
            titles: ["A child is at risk", "Scam or fraud", "Someone else's work", "Something else"],
            group: "Rights",
            contactTitle: "Complaints officer"
        )
    }

    static func hindi() throws -> ReportCatalogue {
        try catalogue(
            titles: ["किसी बच्चे को खतरा है", "धोखाधड़ी", "किसी और का काम", "कुछ और"],
            group: "अधिकार",
            contactTitle: "शिकायत अधिकारी"
        )
    }

    /// The golden catalogue with its words in one language.
    static func catalogue(titles: [String], group: String, contactTitle: String) throws -> ReportCatalogue {
        let urgent = try clockID("urgent")
        let standard = try clockID("standard")
        return ReportCatalogue(
            version: 3,
            issuedDate: Date(timeIntervalSince1970: 1_800_000_000),
            reasons: [
                Reason(
                    id: try reasonID("child-safety"),
                    title: titles[0],
                    clockID: urgent,
                    requiresDetails: true,
                    isPinned: true
                ),
                Reason(
                    id: try reasonID("scam"),
                    title: titles[1],
                    summary: "Asking for money or details under false pretences",
                    subjects: [.item, .message],
                    clockID: standard,
                    asks: [.links, .evidence]
                ),
                Reason(
                    id: try reasonID("copyright"),
                    title: titles[2],
                    subjects: [.item, .media],
                    clockID: standard,
                    asks: [.onBehalf, .contact],
                    group: group,
                    extras: ["category": "rights"]
                ),
                Reason(id: try reasonID("other"), title: titles[3], requiresDetails: true, isAnonymous: true)
            ],
            clocks: [
                ResponseClock(id: urgent, acknowledgeWithin: .seconds(3_600), resolveWithin: .seconds(86_400)),
                ResponseClock(id: standard, acknowledgeWithin: .seconds(86_400), resolveWithin: .seconds(1_296_000))
            ],
            contact: ReportCatalogue.Contact(
                title: contactTitle,
                name: "Complaints desk",
                email: "complaints@example.com",
                url: try #require(URL(string: "https://example.com/complaints"))
            ),
            appealRoute: try #require(URL(string: "https://example.org/appeals"))
        )
    }

    static func reasonID(_ text: String) throws -> Reason.ID {
        try #require(Reason.ID(rawValue: text))
    }

    static func clockID(_ text: String) throws -> ResponseClock.ID {
        try #require(ResponseClock.ID(rawValue: text))
    }
}
