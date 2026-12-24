import Foundation
import NamusKitModeration
import Testing

/// The text screen format: a strict JSON document that carries a screen's detectors and the named lists they read,
/// read by `TextScreen(document:)` and written by `document()`, with every problem refused at its JSON path.
struct TextScreenDocumentTests {
    // MARK: Golden documents

    /// A document with every kind of detector, each field set, lists of every shape, and limits.
    static let golden = """
        {
          "v": 1,
          "detectors": [
            {"id": "phone", "type": "digits", "class": "contact", "minRun": 10, "maxGap": 2,
             "numberWords": ["numbers.en"], "multipliers": ["multipliers.en"], "prefixes": ["0"], "leading": [7, 8]},
            {"id": "card", "type": "checkedNumber", "class": "payment-card", "length": 16, "checksum": "luhn",
             "maxGap": 1},
            {"id": "identity", "type": "checkedNumber", "class": "identity-number", "length": 12,
             "checksum": "verhoeff", "maxGap": 0},
            {"id": "links", "type": "links", "class": "contact", "schemes": ["http", "https"], "tlds": ["tlds"],
             "spelledForms": ["dots.en"], "hosts": ["short-links"], "allowedHosts": ["example.org"]},
            {"id": "email", "type": "email", "class": "contact", "spelledForms": ["ats.en"]},
            {"id": "scams", "type": "words", "class": "scam", "lists": ["scams.en"]},
            {"id": "reserved", "type": "reservedNames", "class": "reserved-name", "lists": ["reserved.en"]}
          ],
          "limits": {"maxLength": 5000, "maxFindings": 20},
          "lists": {
            "numbers.en": [{"text": "zero", "value": 0}, {"text": "nine", "value": 9}],
            "multipliers.en": [{"text": "double", "value": 2}],
            "tlds": ["com", "org"],
            "dots.en": ["dot com"],
            "short-links": ["go.example.com"],
            "ats.en": ["at"],
            "scams.en": ["lottery", {"text": "easy money", "mode": "phrase"},
                         {"text": "prize", "class": "prize", "mode": "prefix"}],
            "reserved.en": ["support"]
          }
        }
        """

    /// The golden document's screen, built in code.
    static func goldenScreen() throws -> TextScreen {
        try TextScreen(
            detectors: [
                .digits(
                    id: "phone", class: "contact", minRun: 10, maxGap: 2, numberWords: ["numbers.en"],
                    multipliers: ["multipliers.en"], prefixes: ["0"], leading: [7, 8]
                ),
                .checkedNumber(id: "card", class: "payment-card", length: 16, checksum: .luhn),
                .checkedNumber(id: "identity", class: "identity-number", length: 12, checksum: .verhoeff, maxGap: 0),
                .links(
                    id: "links", class: "contact", schemes: ["http", "https"], tlds: ["tlds"],
                    spelledForms: ["dots.en"], hosts: ["short-links"], allowedHosts: ["example.org"]
                ),
                .email(id: "email", class: "contact", spelledForms: ["ats.en"]),
                .words(id: "scams", class: "scam", lists: ["scams.en"]),
                .reservedNames(id: "reserved", class: "reserved-name", lists: ["reserved.en"])
            ],
            lists: [
                "numbers.en": [TextScreen.Entry("zero", value: 0), TextScreen.Entry("nine", value: 9)],
                "multipliers.en": [TextScreen.Entry("double", value: 2)],
                "tlds": ["com", "org"],
                "dots.en": ["dot com"],
                "short-links": ["go.example.com"],
                "ats.en": ["at"],
                "scams.en": [
                    "lottery", TextScreen.Entry("easy money", mode: .phrase),
                    TextScreen.Entry("prize", class: "prize", mode: .prefix)
                ],
                "reserved.en": ["support"]
            ],
            limits: TextScreen.Limits(maximumLength: 5_000, maximumFindings: 20)
        )
    }

    @Test("The golden document reads as the screen built in code")
    func readsTheGoldenDocument() throws {
        #expect(try TextScreen(document: Data(Self.golden.utf8)) == Self.goldenScreen())
    }

    @Test("The screen writes the golden document back, as the same JSON")
    func writesTheGoldenDocument() throws {
        let written = try JSONSerialization.jsonObject(with: try Self.goldenScreen().document()) as? NSDictionary
        let golden = try JSONSerialization.jsonObject(with: Data(Self.golden.utf8)) as? NSDictionary
        #expect(written != nil)
        #expect(written == golden)
    }

    @Test("A screen is written as canonical JSON: keys sorted, no spaces, its limits, a plain entry as its text")
    func writesCanonicalJSON() throws {
        let screen = try TextScreen(
            detectors: [.words(id: "scams", class: "scam", lists: ["scams.en"])],
            lists: ["scams.en": ["lottery", TextScreen.Entry("prize", mode: .prefix)]]
        )
        let expected = #"{"detectors":[{"class":"scam","id":"scams","lists":["scams.en"],"type":"words"}],"#
            + #""limits":{"maxFindings":100,"maxLength":20000},"#
            + #""lists":{"scams.en":["lottery",{"mode":"prefix","text":"prize"}]},"v":1}"#
        #expect(String(bytes: screen.document(), encoding: .utf8) == expected)
    }

    @Test("What a screen writes, it reads back as the same screen")
    func roundTrip() throws {
        let screen = try Self.goldenScreen()
        #expect(try TextScreen(document: screen.document()) == screen)
    }

    @Test("Keys a document leaves out take the format's defaults")
    func defaults() throws {
        let document = #"{"v":1,"detectors":[{"id":"number","type":"digits","class":"contact"},"#
            + #"{"id":"card","type":"checkedNumber","class":"card","length":16,"checksum":"luhn"}]}"#
        let expected = try TextScreen(
            detectors: [
                .digits(id: "number", class: "contact", minRun: 8, maxGap: 1),
                .checkedNumber(id: "card", class: "card", length: 16, checksum: .luhn, maxGap: 1)
            ],
            limits: TextScreen.Limits(maximumLength: 20_000, maximumFindings: 100)
        )
        #expect(try TextScreen(document: Data(document.utf8)) == expected)
        let oneLimit = #"{"v":1,"detectors":[],"limits":{"maxFindings":5}}"#
        let limits = try TextScreen(document: Data(oneLimit.utf8)).limits
        #expect(limits == TextScreen.Limits(maximumLength: 20_000, maximumFindings: 5))
    }

    @Test("A screen read from a document finds what the screen built in code finds")
    func readScreenFinds() throws {
        let screen = try TextScreen(document: Data(Self.golden.utf8))
        #expect(screen.found(in: "Ring 07123 456789 or win the lottery") == [
            Found("phone", "contact", "07123 456789"), Found("scams", "scam", "lottery")
        ])
    }

    // MARK: Problems, each at its path

    /// A document with one problem, the path the problem is at, and what the problem is.
    struct Broken: Sendable, CustomTestStringConvertible {
        let document: String
        let path: String
        let problem: TextScreen.DocumentProblem

        init(_ document: String, _ path: String, _ problem: TextScreen.DocumentProblem) {
            self.document = document
            self.path = path
            self.problem = problem
        }

        var testDescription: String { "\(path) \(problem)" }
    }

    /// A document holding `detector` and, when given, `lists`.
    static func document(_ detector: String, lists: String? = nil) -> String {
        #"{"v":1,"detectors":[\#(detector)]"# + (lists.map { #","lists":\#($0)}"# } ?? "}")
    }

    static let digits = #""id":"d","type":"digits","class":"c""#
    static let words = #""id":"w","type":"words","class":"c","lists":["w"]"#

    @Test("A document with a problem is refused with the problem's JSON path", arguments: broken)
    func refused(_ broken: Broken) {
        #expect(throws: TextScreen.DocumentError(path: broken.path, problem: broken.problem)) {
            try TextScreen(document: Data(broken.document.utf8))
        }
    }

    @Test("A screen built in code is refused at the path its problem would have in its document")
    func refusedInCode() {
        #expect(throws: TextScreen.DocumentError(path: "/detectors/1/minRun", problem: .outOfRange)) {
            try TextScreen(detectors: [
                .email(id: "email", class: "contact"), .digits(id: "number", class: "contact", minRun: 0)
            ])
        }
        #expect(throws: TextScreen.DocumentError(path: "/detectors/0/lists/0", problem: .unknownList)) {
            try TextScreen(detectors: [.words(id: "words", class: "listed", lists: ["missing"])])
        }
        #expect(throws: TextScreen.DocumentError(path: "/limits/maxFindings", problem: .outOfRange)) {
            try TextScreen(detectors: [], limits: .init(maximumFindings: 0))
        }
    }

    @Test("A document error is logged by its problem alone, never its path")
    func logDescription() {
        let error = TextScreen.DocumentError(path: "/lists/private.names/0", problem: .invalidValue)
        #expect(error.logDescription == "TextScreen.DocumentError.invalidValue")
    }
}

/// The documents with a problem, each at its path.
extension TextScreenDocumentTests {
    static let broken: [Broken] = documentProblems + detectorProblems + listProblems + limitProblems

    static let documentProblems: [Broken] = [
        Broken("{", "", .malformed),
        Broken(#"{"v":1,"v":1,"detectors":[]}"#, "", .malformed),
        Broken("[]", "", .wrongType),
        Broken(#"{"detectors":[]}"#, "/v", .missingKey),
        Broken(#"{"v":"1","detectors":[]}"#, "/v", .wrongType),
        Broken(#"{"v":1.5,"detectors":[]}"#, "/v", .wrongType),
        Broken(#"{"v":0,"detectors":[]}"#, "/v", .outOfRange),
        Broken(#"{"v":2,"detectors":[]}"#, "/v", .newerVersion),
        Broken(#"{"v":1}"#, "/detectors", .missingKey),
        Broken(#"{"v":1,"detectors":{}}"#, "/detectors", .wrongType),
        Broken(#"{"v":1,"detectors":[],"rules":[]}"#, "/rules", .unexpectedKey),
        Broken(#"{"v":1,"detectors":[],"lists":[]}"#, "/lists", .wrongType),
        Broken(#"{"v":1,"detectors":[7]}"#, "/detectors/0", .wrongType)
    ]

    static let detectorProblems: [Broken] = [
        Broken(document(#"{"type":"email","class":"c"}"#), "/detectors/0/id", .missingKey),
        Broken(document(#"{"id":"Email","type":"email","class":"c"}"#), "/detectors/0/id", .invalidName),
        Broken(document(#"{"id":"e","type":"email"}"#), "/detectors/0/class", .missingKey),
        Broken(document(#"{"id":"e","type":"email","class":"a b"}"#), "/detectors/0/class", .invalidName),
        Broken(document(#"{"id":"e","class":"c"}"#), "/detectors/0/type", .missingKey),
        Broken(document(#"{"id":"e","type":"telepathy","class":"c"}"#), "/detectors/0/type", .unknownDetectorType),
        Broken(document(#"{"id":"e","type":"email","class":"c","minRun":8}"#), "/detectors/0/minRun", .unexpectedKey),
        Broken(
            #"{"v":1,"detectors":[{"id":"e","type":"email","class":"c"},{"id":"e","type":"email","class":"c"}]}"#,
            "/detectors/1/id", .repeatedID
        ),
        Broken(document("{\(digits),\"minRun\":0}"), "/detectors/0/minRun", .outOfRange),
        Broken(document("{\(digits),\"minRun\":\"8\"}"), "/detectors/0/minRun", .wrongType),
        Broken(document("{\(digits),\"maxGap\":17}"), "/detectors/0/maxGap", .outOfRange),
        Broken(document("{\(digits),\"leading\":[10]}"), "/detectors/0/leading/0", .outOfRange),
        Broken(document("{\(digits),\"prefixes\":[\"+44\"]}"), "/detectors/0/prefixes/0", .invalidValue),
        Broken(document("{\(digits),\"numberWords\":[\"n\"]}"), "/detectors/0/numberWords/0", .unknownList),
        Broken(document("{\(digits),\"multipliers\":\"m\"}"), "/detectors/0/multipliers", .wrongType),
        Broken(
            document(#"{"id":"n","type":"checkedNumber","class":"c","checksum":"luhn"}"#),
            "/detectors/0/length", .missingKey
        ),
        Broken(
            document(#"{"id":"n","type":"checkedNumber","class":"c","length":12,"checksum":"crc"}"#),
            "/detectors/0/checksum", .invalidValue
        ),
        Broken(document(#"{"id":"l","type":"links","class":"c","schemes":["ht tp"]}"#), "/detectors/0/schemes/0",
               .invalidValue),
        Broken(
            document(#"{"id":"l","type":"links","class":"c","allowedHosts":["example..org"]}"#),
            "/detectors/0/allowedHosts/0", .invalidValue
        ),
        Broken(document(#"{"id":"w","type":"words","class":"c"}"#), "/detectors/0/lists", .missingKey)
    ]

    static let listProblems: [Broken] = [
        Broken(document("{\(words)}", lists: #"{"Words":[]}"#), "/lists/Words", .invalidName),
        Broken(document("{\(words)}", lists: #"{"w":"lottery"}"#), "/lists/w", .wrongType),
        Broken(document("{\(words)}", lists: #"{"w":[7]}"#), "/lists/w/0", .wrongType),
        Broken(document("{\(words)}", lists: #"{"w":[{"mode":"token"}]}"#), "/lists/w/0/text", .missingKey),
        Broken(document("{\(words)}", lists: #"{"w":[{"text":"x","weight":2}]}"#), "/lists/w/0/weight", .unexpectedKey),
        Broken(document("{\(words)}", lists: #"{"w":[{"text":"x","mode":"fuzzy"}]}"#), "/lists/w/0/mode",
               .invalidValue),
        Broken(document("{\(words)}", lists: #"{"w":[{"text":"x","class":"Scam"}]}"#), "/lists/w/0/class",
               .invalidName),
        Broken(document("{\(words)}", lists: #"{"w":["easy money"]}"#), "/lists/w/0", .invalidValue),
        Broken(document("{\(words)}", lists: #"{"w":["!?"]}"#), "/lists/w/0", .invalidValue),
        Broken(document("{\(words)}", lists: #"{"w":[{"text":"x","value":1}]}"#), "/lists/w/0/value", .unexpectedKey),
        Broken(document("{\(digits),\"numberWords\":[\"n\"]}", lists: #"{"n":["nine"]}"#), "/lists/n/0/value",
               .missingKey),
        Broken(
            document("{\(digits),\"numberWords\":[\"n\"]}", lists: #"{"n":[{"text":"nine","value":10}]}"#),
            "/lists/n/0/value", .outOfRange
        ),
        Broken(
            document("{\(digits),\"numberWords\":[\"n\"]}", lists: #"{"n":[{"text":"nine nine","value":9}]}"#),
            "/lists/n/0/text", .invalidValue
        ),
        Broken(
            document("{\(digits),\"multipliers\":[\"m\"]}", lists: #"{"m":[{"text":"double","value":1}]}"#),
            "/lists/m/0/value", .outOfRange
        ),
        Broken(document(#"{"id":"l","type":"links","class":"c","tlds":["t"]}"#, lists: #"{"t":[""]}"#),
               "/lists/t/0", .invalidValue),
        Broken(
            document(
                #"{"id":"l","type":"links","class":"c","tlds":["t"]}"#, lists: #"{"t":[{"text":"com","mode":"token"}]}"#
            ),
            "/lists/t/0/mode", .unexpectedKey
        ),
        Broken(document(#"{"id":"l","type":"links","class":"c","hosts":["h"]}"#, lists: #"{"h":["bit .ly"]}"#),
               "/lists/h/0", .invalidValue)
    ]

    static let limitProblems: [Broken] = [
        Broken(#"{"v":1,"detectors":[],"limits":[]}"#, "/limits", .wrongType),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxLength":"5"}}"#, "/limits/maxLength", .wrongType),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxLength":0}}"#, "/limits/maxLength", .outOfRange),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxLength":1000001}}"#, "/limits/maxLength", .outOfRange),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxFindings":0}}"#, "/limits/maxFindings", .outOfRange),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxFindings":10001}}"#, "/limits/maxFindings", .outOfRange),
        Broken(#"{"v":1,"detectors":[],"limits":{"maxWords":5}}"#, "/limits/maxWords", .unexpectedKey)
    ]
}
