import Foundation
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// The relay vectors' `text-screen` area: documents in the text screen format, texts, and what the kit's screen finds
/// in each, or why it refuses a document, so a relay's detectors read the same format and find the same things.
///
/// Each sample holds what the format's rules say the screen finds, as the text each finding covers; the area's
/// committed file holds the findings the screen makes, each with its detector's ID, its class, and its span as
/// Unicode-scalar offsets into the text as given, the end excluded. Texts and lists are neutral: everyday or made-up
/// words and numbers, and hosts at example.com and example.org only.
struct TextScreenVectorTests {
    // MARK: Screens

    /// The screens the samples read, by the name their cases start with: the default, one for each family of
    /// detectors with lists of every kind, in English and Hindi, and two that show the limits.
    enum Screen: String, Sendable, CaseIterable {
        case contactDetails = "contact-details"
        case numbers
        case links
        case words
        case fewFindings = "few-findings"
        case shortLength = "short-length"

        func make() throws -> TextScreen {
            switch self {
            case .contactDetails:
                return TextScreen.contactDetails
            case .numbers:
                return try TextScreenVectorTests.numbers()
            case .links:
                return try TextScreenVectorTests.links()
            case .words:
                return try TextScreenVectorTests.words()
            case .fewFindings:
                return try TextScreen(
                    detectors: [.digits(id: "number", class: "contact"), .email(id: "email", class: "contact")],
                    limits: .init(maximumFindings: 2)
                )
            case .shortLength:
                return try TextScreen(
                    detectors: [.digits(id: "number", class: "contact")], limits: .init(maximumLength: 12)
                )
            }
        }
    }

    /// Numbers: digits with number words and multipliers, digits after a prefix with a leading digit, and numbers
    /// that pass a checksum.
    static func numbers() throws -> TextScreen {
        try TextScreen(
            detectors: [
                .digits(
                    id: "number", class: "contact", numberWords: ["numbers.en", "numbers.hi"],
                    multipliers: ["multipliers.en"]
                ),
                .digits(id: "mobile", class: "phone", minRun: 10, prefixes: ["0", "990"], leading: [5]),
                .checkedNumber(id: "card", class: "payment-card", length: 16, checksum: .luhn),
                .checkedNumber(id: "identity", class: "identity-number", length: 12, checksum: .verhoeff)
            ],
            lists: [
                "numbers.en": ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
                    .enumerated().map { TextScreen.Entry($1, value: $0) },
                "numbers.hi": [
                    TextScreen.Entry("\u{090F}\u{0915}", value: 1), TextScreen.Entry("\u{0928}\u{094C}", value: 9)
                ],
                "multipliers.en": [TextScreen.Entry("double", value: 2), TextScreen.Entry("triple", value: 3)]
            ]
        )
    }

    /// Links in every form, and email addresses with a spelled-out at sign.
    static func links() throws -> TextScreen {
        try TextScreen(
            detectors: [
                .links(
                    id: "links", class: "contact", schemes: ["http", "https"], tlds: ["tlds"],
                    spelledForms: ["dots.en", "dots.hi"], hosts: ["short-links"], allowedHosts: ["example.org"]
                ),
                .email(id: "email", class: "contact", spelledForms: ["ats.en"])
            ],
            lists: [
                "tlds": ["com", "net", "org"],
                "dots.en": ["dot com", "(dot) org"],
                "dots.hi": ["\u{0921}\u{0949}\u{091F} \u{0915}\u{0949}\u{092E}"],
                "short-links": ["go.example.com"],
                "ats.en": ["at", "at the rate"]
            ]
        )
    }

    /// Words in every mode, with their classes, and reserved names.
    static func words() throws -> TextScreen {
        try TextScreen(
            detectors: [
                .words(id: "words", class: "listed", lists: ["words.en", "words.hi"]),
                .reservedNames(id: "reserved", class: "reserved-name", lists: ["reserved.en"])
            ],
            lists: [
                "words.en": [
                    "lottery", TextScreen.Entry("easy money", class: "scam", mode: .phrase),
                    TextScreen.Entry("prize", class: "prize", mode: .prefix), TextScreen.Entry("sweet", mode: .skeleton)
                ],
                "words.hi": ["\u{091A}\u{093E}\u{0901}\u{0926}"],
                "reserved.en": ["support", "help desk"]
            ]
        )
    }

    // MARK: Samples

    /// A text, the screen it's read with, and what the format's rules say the screen finds in it.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let screen: Screen
        let text: String
        let found: [Found]

        var testDescription: String { name }

        init(_ name: String, _ screen: Screen, _ text: String, _ found: [Found]) {
            self.name = "\(screen.rawValue)-\(name)"
            self.screen = screen
            self.text = text
            self.found = found
        }
    }

    @Test(arguments: samples)
    func eachSampleFindsWhatTheRulesSay(_ sample: Sample) throws {
        #expect(try sample.screen.make().found(in: sample.text) == sample.found)
    }

    // MARK: Refused documents

    /// A document with one problem, and the problem at its path.
    struct Refusal: Sendable, CustomTestStringConvertible {
        let name: String
        let document: String
        let path: String
        let problem: TextScreen.DocumentProblem

        var testDescription: String { name }

        init(_ name: String, _ document: String, _ path: String, _ problem: TextScreen.DocumentProblem) {
            self.name = "refused-\(name)"
            self.document = document
            self.path = path
            self.problem = problem
        }
    }

    @Test(arguments: refusals)
    func eachRefusalIsAtItsPath(_ refusal: Refusal) {
        #expect(throws: TextScreen.DocumentError(path: refusal.path, problem: refusal.problem)) {
            try TextScreen(document: Data(refusal.document.utf8))
        }
    }

    // MARK: The area

    /// What a case gives: a document's bytes, and the text when it's screened.
    struct Input: Encodable, Sendable {
        let document: String
        let text: String?
    }

    /// What a case expects: the findings, or the problem that refuses the document.
    struct Expect: Encodable, Sendable {
        let findings: [Span]?
        let error: Problem?
    }

    /// A finding as a relay reads it: its detector's ID, its class, and its span as Unicode-scalar offsets into the
    /// text as given, the end excluded.
    struct Span: Encodable, Sendable {
        let detector: String
        let `class`: String
        let span: [Int]
    }

    /// Why a document is refused: the JSON Pointer of the value, and the problem's name.
    struct Problem: Encodable, Sendable {
        let path: String
        let problem: String
    }

    @Test func theTextScreenAreaIsWhatTheKitMakes() throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            let screen = try sample.screen.make()
            let scalars = sample.text.unicodeScalars
            let spans = screen.findings(in: sample.text).map { finding in
                Span(detector: finding.detectorID, class: finding.class, span: [
                    scalars.distance(from: scalars.startIndex, to: finding.range.lowerBound),
                    scalars.distance(from: scalars.startIndex, to: finding.range.upperBound)
                ])
            }
            let document = try #require(String(bytes: screen.document(), encoding: .utf8))
            cases.append(RelayVectors.Case(
                sample.name,
                input: Input(document: document, text: sample.text),
                expect: Expect(findings: spans, error: nil)
            ))
        }
        for refusal in Self.refusals {
            let problem: Problem
            do {
                _ = try TextScreen(document: Data(refusal.document.utf8))
                Issue.record("\(refusal.name) is read")
                continue
            } catch {
                problem = Problem(path: error.path, problem: error.problem.rawValue)
            }
            cases.append(RelayVectors.Case(
                refusal.name,
                input: Input(document: refusal.document, text: nil),
                expect: Expect(findings: nil, error: problem)
            ))
        }
        try RelayVectors.check(area: "text-screen", cases)
    }
}

/// The samples, each with what the format's rules say the screen finds, and the refused documents.
extension TextScreenVectorTests {
    static let samples: [Sample] = contactDetailsSamples + numberSamples + linkSamples + wordSamples + limitSamples

    static let contactDetailsSamples = [
        Sample("eight-digits", .contactDetails, "call 12345678 now", [Found("number", "contact", "12345678")]),
        Sample("seven-digits-not-found", .contactDetails, "call 1234567 now", []),
        Sample("any-first-digit-and-no-prefix", .contactDetails, "+0 1234567", [
            Found("number", "contact", "0 1234567")
        ]),
        Sample("digits-split-by-emoji", .contactDetails, "1\u{1F642}2\u{1F642}3\u{1F642}45678", [
            Found("number", "contact", "1\u{1F642}2\u{1F642}3\u{1F642}45678")
        ]),
        Sample(
            "digits-split-by-a-joined-emoji", .contactDetails, "1\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}2345678", [
            Found("number", "contact", "1\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}2345678")
        ]),
        Sample(
            "digits-with-zero-width-joiners", .contactDetails,
            "1\u{200D}2\u{200D}3\u{200D}4\u{200D}5\u{200D}6\u{200D}78", [
            Found("number", "contact", "1\u{200D}2\u{200D}3\u{200D}4\u{200D}5\u{200D}6\u{200D}78")
        ]),
        Sample("digits-with-a-zero-width-space-and-a-soft-hyphen", .contactDetails, "1234\u{200B}5\u{00AD}678", [
            Found("number", "contact", "1234\u{200B}5\u{00AD}678")
        ]),
        Sample(
            "digits-devanagari", .contactDetails, "\u{0967}\u{0968}\u{0969}\u{096A}\u{096B}\u{096C}\u{096D}\u{096E}", [
            Found("number", "contact", "\u{0967}\u{0968}\u{0969}\u{096A}\u{096B}\u{096C}\u{096D}\u{096E}")
        ]),
        Sample("digits-in-mixed-scripts", .contactDetails, "\u{0BE7}\u{0BE8} \u{096A}\u{096B} 5678", [
            Found("number", "contact", "\u{0BE7}\u{0BE8} \u{096A}\u{096B} 5678")
        ]),
        Sample(
            "digits-fullwidth-circled-and-keycaps", .contactDetails,
            "\u{FF11}\u{FF12}\u{2462}\u{2463}5\u{FE0F}\u{20E3}678", [
            Found("number", "contact", "\u{FF11}\u{FF12}\u{2462}\u{2463}5\u{FE0F}\u{20E3}678")
        ]),
        Sample("digits-with-separators", .contactDetails, "(1234)56-7.8", [Found("number", "contact", "1234)56-7.8")]),
        Sample("digits-gap-too-wide", .contactDetails, "1234 - 5678", []),
        Sample("digits-a-bracket-and-a-space-between", .contactDetails, "(1234) 5678", []),
        Sample("digits-a-letter-between", .contactDetails, "1234a5678", []),
        Sample("email-and-its-domain", .contactDetails, "write to name@example.com.", [
            Found("email", "contact", "name@example.com"), Found("links", "contact", "example.com")
        ]),
        Sample("link-with-a-scheme", .contactDetails, "see https://example.zz/page", [
            Found("links", "contact", "https://example.zz")
        ]),
        Sample("bare-domain-not-on-the-list", .contactDetails, "see example.zz", []),
        Sample("nothing", .contactDetails, "Meet at the north gate at 5.", [])
    ]

    static let numberSamples = [
        Sample("number-words", .numbers, "nine eight 7 6 five 4 three two", [
            Found("number", "contact", "nine eight 7 6 five 4 three two")
        ]),
        Sample("number-words-in-hindi", .numbers, "\u{0928}\u{094C} \u{090F}\u{0915} 234567", [
            Found("number", "contact", "\u{0928}\u{094C} \u{090F}\u{0915} 234567")
        ]),
        Sample("multipliers", .numbers, "double nine 123 triple 4", [
            Found("number", "contact", "double nine 123 triple 4")
        ]),
        Sample("a-prefix-and-a-leading-digit", .numbers, "+990 5123 456789", [
            Found("number", "contact", "990 5123 456789"), Found("mobile", "phone", "990 5123 456789")
        ]),
        Sample("a-leading-digit-not-listed", .numbers, "4123 456789", [Found("number", "contact", "4123 456789")]),
        Sample("luhn", .numbers, "4111 1111 1111 1111", [
            Found("number", "contact", "4111 1111 1111 1111"), Found("card", "payment-card", "4111 1111 1111 1111")
        ]),
        Sample("luhn-check-digit-wrong", .numbers, "4111 1111 1111 1112", [
            Found("number", "contact", "4111 1111 1111 1112")
        ]),
        Sample("verhoeff", .numbers, "3141 5926 5351", [
            Found("number", "contact", "3141 5926 5351"), Found("identity", "identity-number", "3141 5926 5351")
        ]),
        // The check digit a permutation table with two entries swapped gives: only the standard tables refuse it.
        Sample("verhoeff-check-digit-wrong", .numbers, "3141 5926 5352", [Found("number", "contact", "3141 5926 5352")])
    ]

    static let linkSamples = [
        Sample("spelled-out-ending", .links, "visit example dot com", [Found("links", "contact", "example dot com")]),
        Sample("spelled-out-ending-in-brackets", .links, "example [DOT] org", [
            Found("links", "contact", "example [DOT] org")
        ]),
        Sample("spelled-out-ending-in-hindi", .links, "example \u{0921}\u{0949}\u{091F} \u{0915}\u{0949}\u{092E}", [
            Found("links", "contact", "example \u{0921}\u{0949}\u{091F} \u{0915}\u{0949}\u{092E}")
        ]),
        Sample("allowed-host", .links, "https://example.org/page and www.example.org", []),
        Sample("listed-host", .links, "go.example.com/abc", [Found("links", "contact", "go.example.com")]),
        Sample("spelled-out-at", .links, "name at example.com", [
            Found("email", "contact", "name at example.com"), Found("links", "contact", "example.com")
        ]),
        Sample("spelled-out-at-of-three-words", .links, "name (at the rate) example.org", [
            Found("email", "contact", "name (at the rate) example.org")
        ]),
        Sample("spelled-out-at-inside-a-name", .links, "stay-at-home.com", [
            Found("links", "contact", "stay-at-home.com")
        ])
    ]

    static let wordSamples = [
        Sample("token-folded", .words, "Win the \u{FF2C}\u{FF2F}\u{FF34}\u{FF34}\u{FF25}\u{FF32}\u{FF39}!", [
            Found("words", "listed", "\u{FF2C}\u{FF2F}\u{FF34}\u{FF34}\u{FF25}\u{FF32}\u{FF39}")
        ]),
        Sample("token-with-a-zero-width-joiner", .words, "lot\u{200D}tery", [
            Found("words", "listed", "lot\u{200D}tery")
        ]),
        Sample("token-not-a-whole-word", .words, "lotteryman", []),
        Sample("phrase", .words, "Easy, money", [Found("words", "scam", "Easy, money")]),
        Sample("prefix", .words, "prizes", [Found("words", "prize", "prizes")]),
        Sample("skeleton", .words, "sweeeeet", [Found("words", "listed", "sweeeeet")]),
        Sample("devanagari-typed-either-way", .words, "\u{091A}\u{093E}\u{0902}\u{0926}", [
            Found("words", "listed", "\u{091A}\u{093E}\u{0902}\u{0926}")
        ]),
        Sample("reserved-name", .words, "The Help  Desk", [Found("reserved", "reserved-name", "Help  Desk")]),
        Sample("reserved-name-not-a-whole-word", .words, "supporter", [])
    ]

    static let limitSamples = [
        Sample("first-two", .fewFindings, "name@example.com 11111111, 22222222", [
            Found("email", "contact", "name@example.com"), Found("number", "contact", "11111111")
        ]),
        Sample(
            "read-up-to-the-limit", .shortLength, "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467} 1234567890 87654321", [
            Found("number", "contact", "1234567890")
        ])
    ]

    static let refusals = [
        Refusal("malformed", "{", "", .malformed),
        Refusal("repeated-key", #"{"v":1,"v":1,"detectors":[]}"#, "", .malformed),
        Refusal("newer-version", #"{"v":2,"detectors":[]}"#, "/v", .newerVersion),
        Refusal("no-detectors", #"{"v":1}"#, "/detectors", .missingKey),
        Refusal("unexpected-key", #"{"v":1,"detectors":[],"rules":[]}"#, "/rules", .unexpectedKey),
        Refusal(
            "unknown-detector-type", #"{"v":1,"detectors":[{"id":"d","type":"telepathy","class":"c"}]}"#,
            "/detectors/0/type", .unknownDetectorType
        ),
        Refusal(
            "repeated-id",
            #"{"v":1,"detectors":[{"id":"e","type":"email","class":"c"},{"id":"e","type":"email","class":"c"}]}"#,
            "/detectors/1/id", .repeatedID
        ),
        Refusal(
            "invalid-name", #"{"v":1,"detectors":[{"id":"Email","type":"email","class":"c"}]}"#,
            "/detectors/0/id", .invalidName
        ),
        Refusal(
            "min-run-out-of-range", #"{"v":1,"detectors":[{"id":"d","type":"digits","class":"c","minRun":0}]}"#,
            "/detectors/0/minRun", .outOfRange
        ),
        Refusal(
            "unknown-list", #"{"v":1,"detectors":[{"id":"w","type":"words","class":"c","lists":["w"]}]}"#,
            "/detectors/0/lists/0", .unknownList
        ),
        Refusal(
            "number-word-without-its-value",
            #"{"v":1,"detectors":[{"id":"d","type":"digits","class":"c","numberWords":["n"]}],"lists":{"n":["nine"]}}"#,
            "/lists/n/0/value", .missingKey
        ),
        Refusal(
            "token-of-two-words",
            #"{"v":1,"detectors":[{"id":"w","type":"words","class":"c","lists":["w"]}],"lists":{"w":["easy money"]}}"#,
            "/lists/w/0", .invalidValue
        ),
        Refusal("limit-out-of-range", #"{"v":1,"detectors":[],"limits":{"maxFindings":0}}"#, "/limits/maxFindings",
                .outOfRange)
    ]
}
