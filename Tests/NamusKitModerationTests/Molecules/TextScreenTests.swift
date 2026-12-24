import Foundation
import NamusKitModeration
import Testing

/// What a finding comes to in a test: its detector, its class and the text its range covers in the text as given.
struct Found: Hashable, Sendable, CustomTestStringConvertible {
    let detectorID: String
    let `class`: String
    let text: String

    init(_ detectorID: String, _ `class`: String, _ text: String) {
        self.detectorID = detectorID
        self.class = `class`
        self.text = text
    }

    var testDescription: String { "\(detectorID) \(self.class) \"\(text)\"" }
}

extension TextScreen {
    /// What the screen finds in `text`, as the text its findings cover.
    func found(in text: String) -> [Found] {
        findings(in: text).map { Found($0.detectorID, $0.class, String(text[$0.range])) }
    }
}

/// The text screen: each detector's simplest match and miss, findings pointing into the text as it was given, and
/// links and email addresses in each of their forms.
struct TextScreenTests {
    // MARK: Each detector

    @Test("A run of digits as long as the detector asks is found, and a shorter one isn't")
    func digits() throws {
        let screen = try TextScreen(detectors: [.digits(id: "number", class: "contact", minRun: 8)])
        #expect(screen.found(in: "call 12345678 now") == [Found("number", "contact", "12345678")])
        #expect(screen.found(in: "call 1234567 now").isEmpty)
    }

    @Test("A number that passes its checksum is found, and one that fails isn't")
    func checkedNumber() throws {
        let screen = try TextScreen(detectors: [
            .checkedNumber(id: "card", class: "payment-card", length: 16, checksum: .luhn)
        ])
        #expect(screen.found(in: "4111111111111111") == [Found("card", "payment-card", "4111111111111111")])
        #expect(screen.found(in: "4111111111111112").isEmpty)
    }

    @Test("A bare domain ending on the TLD list is found, and one ending elsewhere isn't")
    func links() throws {
        let screen = try TextScreen(
            detectors: [.links(id: "links", class: "contact", tlds: ["tlds"])],
            lists: ["tlds": ["com", "org"]]
        )
        #expect(screen.found(in: "see example.com today") == [Found("links", "contact", "example.com")])
        #expect(screen.found(in: "see example.zz today").isEmpty)
    }

    @Test("An email address is found, and an address with no domain isn't")
    func email() throws {
        let screen = try TextScreen(detectors: [.email(id: "email", class: "contact")])
        #expect(screen.found(in: "write to name@example.com.") == [Found("email", "contact", "name@example.com")])
        #expect(screen.found(in: "write to name@example").isEmpty)
    }

    @Test("A listed word is found with its class, and another word isn't")
    func words() throws {
        let screen = try TextScreen(
            detectors: [.words(id: "scams", class: "scam", lists: ["scams.en"])],
            lists: ["scams.en": ["lottery"]]
        )
        #expect(screen.found(in: "You won the Lottery!") == [Found("scams", "scam", "Lottery")])
        #expect(screen.found(in: "You won the race!").isEmpty)
    }

    @Test("A reserved name is found as a whole word, and a longer word isn't")
    func reservedNames() throws {
        let screen = try TextScreen(
            detectors: [.reservedNames(id: "reserved", class: "reserved-name", lists: ["names"])],
            lists: ["names": ["support", "help desk"]]
        )
        #expect(screen.found(in: "Support") == [Found("reserved", "reserved-name", "Support")])
        #expect(screen.found(in: "The Help  Desk") == [Found("reserved", "reserved-name", "Help  Desk")])
        #expect(screen.found(in: "supporter").isEmpty)
    }

    // MARK: Findings

    @Test("A finding's range is in the text as given, however the text was typed")
    func rangesAreInTheOriginalText() throws {
        let screen = try TextScreen(
            detectors: [.words(id: "scams", class: "scam", lists: ["scams.en"])],
            lists: ["scams.en": ["lottery"]]
        )
        let text = "Ｃafé ＬＯＴＴ\u{00AD}ＥＲＹ\u{1F389}"
        let findings = screen.findings(in: text)
        #expect(findings.map { text[$0.range] } == ["ＬＯＴＴ\u{00AD}ＥＲＹ"])
    }

    @Test("Findings come in the order they start, and those starting together in the order of their detectors")
    func order() throws {
        let screen = try TextScreen(
            detectors: [
                .email(id: "email", class: "contact"),
                .links(id: "links", class: "contact", tlds: ["tlds"]),
                .digits(id: "number", class: "contact", minRun: 8)
            ],
            lists: ["tlds": ["com"]]
        )
        #expect(screen.found(in: "12345678 or example.com or name@example.com") == [
            Found("number", "contact", "12345678"),
            Found("links", "contact", "example.com"),
            Found("email", "contact", "name@example.com"),
            Found("links", "contact", "example.com")
        ])
    }

    @Test("A screen with no detectors finds nothing")
    func noDetectors() throws {
        #expect(try TextScreen(detectors: []).findings(in: "12345678 example.com").isEmpty)
    }

    // MARK: Links

    @Test("A link with a listed scheme is found with its host, whatever the host's ending")
    func linkWithAScheme() throws {
        let screen = try TextScreen(detectors: [.links(id: "links", class: "contact", schemes: ["https"])])
        #expect(screen.found(in: "go to HTTPS://example.zz/a/page now") == [
            Found("links", "contact", "HTTPS://example.zz")
        ])
        #expect(screen.found(in: "go to ftp://example.zz now").isEmpty, "a scheme that isn't listed")
        #expect(screen.found(in: "go to https:// now").isEmpty, "a scheme with no host")
    }

    @Test("A link with a scheme is one finding, not also a bare domain")
    func linkWithASchemeIsOneFinding() throws {
        let screen = try TextScreen(
            detectors: [.links(id: "links", class: "contact", schemes: ["https"], tlds: ["tlds"])],
            lists: ["tlds": ["com"]]
        )
        #expect(screen.found(in: "https://www.example.com") == [Found("links", "contact", "https://www.example.com")])
    }

    @Test("A bare domain is found by its last labels, a TLD of two labels too, and never as the TLD alone")
    func bareDomains() throws {
        let screen = try TextScreen(
            detectors: [.links(id: "links", class: "contact", tlds: ["tlds"])],
            lists: ["tlds": ["com", "co.uk"]]
        )
        #expect(screen.found(in: "shop.example.co.uk, or EXAMPLE.COM.") == [
            Found("links", "contact", "shop.example.co.uk"),
            Found("links", "contact", "EXAMPLE.COM")
        ])
        #expect(screen.found(in: "co.uk and a.b and example..com").isEmpty)
    }

    @Test("A spelled-out ending from the lists is found with the word before it, whatever the allowed hosts")
    func spelledOutLinks() throws {
        let screen = try TextScreen(
            detectors: [
                .links(id: "links", class: "contact", spelledForms: ["dots.en"], allowedHosts: ["example.org"])
            ],
            lists: ["dots.en": ["dot com", "(dot) org"]]
        )
        #expect(screen.found(in: "visit example dot com or example [DOT] org") == [
            Found("links", "contact", "example dot com"),
            Found("links", "contact", "example [DOT] org")
        ])
        #expect(screen.found(in: "dot com").isEmpty, "an ending with no word before it")
    }

    @Test("A listed host is found whatever its ending, and so are the hosts under it")
    func listedHosts() throws {
        let screen = try TextScreen(
            detectors: [.links(id: "links", class: "contact", hosts: ["short-links"])],
            lists: ["short-links": ["go.example.zz"]]
        )
        #expect(screen.found(in: "go.example.zz/abc and www.go.example.zz") == [
            Found("links", "contact", "go.example.zz"),
            Found("links", "contact", "www.go.example.zz")
        ])
        #expect(screen.found(in: "ago.example.zz").isEmpty, "a host only ending in the same letters")
    }

    @Test("A host on the allowed list isn't found, nor a host under it, with or without a scheme", arguments: [
        "example.org", "www.example.org", "https://example.org/page", "HTTPS://Shop.Example.Org"
    ])
    func allowedHosts(_ text: String) throws {
        let screen = try TextScreen(
            detectors: [
                .links(id: "links", class: "contact", schemes: ["https"], tlds: ["tlds"], allowedHosts: ["example.org"])
            ],
            lists: ["tlds": ["com", "org"]]
        )
        #expect(screen.found(in: text).isEmpty)
        #expect(screen.found(in: "example.com") == [Found("links", "contact", "example.com")])
    }

    // MARK: Email

    @Test("An email address is found with what may sit in its name, and spaces around the at sign")
    func emailForms() throws {
        let screen = try TextScreen(detectors: [.email(id: "email", class: "contact")])
        #expect(screen.found(in: "(first.last+shop@mail.example.com)") == [
            Found("email", "contact", "first.last+shop@mail.example.com")
        ])
        #expect(screen.found(in: "name @ example.org") == [Found("email", "contact", "name @ example.org")])
        #expect(screen.found(in: "name＠example.org") == [Found("email", "contact", "name＠example.org")])
        #expect(screen.found(in: "@example.org and name@ and name@10.0.0.1").isEmpty)
    }

    @Test("An email address with its at sign spelled out from the lists is found")
    func spelledOutEmail() throws {
        let screen = try TextScreen(
            detectors: [.email(id: "email", class: "contact", spelledForms: ["ats.en"])],
            lists: ["ats.en": ["at", "at the rate"]]
        )
        #expect(screen.found(in: "name AT example.org, or name (at the rate) example.com") == [
            Found("email", "contact", "name AT example.org"),
            Found("email", "contact", "name (at the rate) example.com")
        ])
        #expect(screen.found(in: "see you at 5.30").isEmpty, "a time isn't a domain")
        #expect(screen.found(in: "stay-at-home.org").isEmpty, "an at inside a name isn't an at sign")
        #expect(screen.found(in: "name-at example.org").isEmpty, "nothing between the name and the at")
        #expect(screen.found(in: "name at-example.org").isEmpty, "nothing between the at and the domain")
    }
}

/// The bounds on the work a text takes.
extension TextScreenTests {
    // MARK: Bounds

    @Test("A screen reads a text up to its maximum length, counted as a person sees the characters")
    func maximumLength() throws {
        // A family emoji is five code points and one character.
        let text = "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467} 1234567890 87654321"
        let number = TextScreen.Detector.digits(id: "number", class: "contact")
        let twelve = try TextScreen(detectors: [number], limits: .init(maximumLength: 12))
        #expect(twelve.found(in: text) == [Found("number", "contact", "1234567890")])
        let nine = try TextScreen(detectors: [number], limits: .init(maximumLength: 9))
        #expect(nine.found(in: text).isEmpty, "the run read up to the limit is seven digits")
    }

    @Test("A screen gives at most its maximum findings: the first, in their order")
    func maximumFindings() throws {
        let screen = try TextScreen(
            detectors: [.digits(id: "number", class: "contact"), .email(id: "email", class: "contact")],
            limits: .init(maximumFindings: 2)
        )
        #expect(screen.found(in: "name@example.com 11111111, 22222222, 33333333") == [
            Found("email", "contact", "name@example.com"), Found("number", "contact", "11111111")
        ])
    }

    @Test("A screen reads 20,000 characters and gives 100 findings unless told otherwise")
    func defaultLimits() throws {
        #expect(TextScreen.Limits().maximumLength == 20_000)
        #expect(TextScreen.Limits().maximumFindings == 100)
        #expect(try TextScreen(detectors: []).limits == TextScreen.Limits())
    }

    /// A screen with every detector and every form, set to read as far as the format lets it: the most separators
    /// between digits, number words and multipliers, prefixes, spelled-out forms, and words in every mode.
    static func everything() throws -> TextScreen {
        try TextScreen(
            detectors: [
                .digits(
                    id: "number", class: "contact", minRun: 8, maxGap: 16, numberWords: ["numbers"],
                    multipliers: ["multipliers"], prefixes: ["0", "44"], leading: [7]
                ),
                .checkedNumber(id: "card", class: "payment-card", length: 16, checksum: .luhn, maxGap: 16),
                .checkedNumber(id: "identity", class: "identity-number", length: 12, checksum: .verhoeff),
                .links(
                    id: "links", class: "contact", schemes: ["http", "https"], tlds: ["tlds"], spelledForms: ["dots"],
                    hosts: ["hosts"], allowedHosts: ["example.org"]
                ),
                .email(id: "email", class: "contact", spelledForms: ["ats"]),
                .words(id: "words", class: "listed", lists: ["words"]),
                .reservedNames(id: "reserved", class: "reserved-name", lists: ["reserved"])
            ],
            lists: [
                "numbers": [TextScreen.Entry("one", value: 1), TextScreen.Entry("nine", value: 9)],
                "multipliers": [TextScreen.Entry("double", value: 2), TextScreen.Entry("triple", value: 3)],
                "tlds": ["com", "co.uk"],
                "dots": ["dot com", "(dot) org"],
                "hosts": ["go.example.com"],
                "ats": ["at", "at the rate"],
                "words": [
                    "lottery", TextScreen.Entry("a a a a", mode: .phrase),
                    TextScreen.Entry("easy money", mode: .phrase),
                    TextScreen.Entry("a", mode: .prefix), TextScreen.Entry("aaaa", mode: .prefix),
                    TextScreen.Entry("sweet", class: "sweet", mode: .skeleton)
                ],
                "reserved": ["support", "a a"]
            ]
        )
    }

    /// Texts that would make a screen that backtracks read the same characters again and again: each a pattern
    /// repeated, cut to its length.
    static let adversarial: [(String, String)] = [
        ("digits split by separators and emoji", "1 \u{1F642}2-3.(4)\u{200D}5\u{1F469}\u{200D}\u{1F467}"),
        ("number words and multipliers", "double nine triple one "),
        ("at signs", "a.b@ @c.d "),
        ("spelled-out at signs", "x at at the rate "),
        ("spelled-out at signs inside a name", "at-at."),
        ("schemes", "https://a.b.c"),
        ("one long host", "a."),
        ("one long word", "a"),
        ("one word again and again", "a "),
        ("spelled-out endings", "x dot com (dot) "),
        ("mixed scripts", "\u{096F}\u{096E}7\u{0966}5 \u{0939}\u{093F}\u{0928}\u{094D}\u{0926}\u{0940} "),
        ("zero-width joiners", "l\u{200D}o\u{200D}t\u{200D}1\u{200D}2 ")
    ]

    @Test("Screening a 10 KB text takes steps linear in its length, however it's made", arguments: adversarial)
    func stepsAreLinear(_ name: String, _ pattern: String) throws {
        let screen = try Self.everything()
        let text = String(String(repeating: pattern, count: 10_240 / pattern.count + 1).prefix(10_240))
        var steps = 0
        _ = screen.findings(in: text, steps: &steps)
        // Each detector reads a character a few times (its digit, its role, the piece it came from); reading the text
        // again from each character, as backtracking does, would be thousands of steps a character.
        #expect(steps >= text.count)
        #expect(steps <= 4 * screen.detectors.count * text.count, "\(steps) steps for \(text.count) characters")
    }

    @Test("A screen's maximum length bounds its steps, however long the text")
    func maximumLengthBoundsTheSteps() throws {
        let everything = try Self.everything()
        let screen = try TextScreen(
            detectors: everything.detectors, lists: everything.lists, limits: .init(maximumLength: 1_000)
        )
        var steps = 0
        _ = screen.findings(in: String(repeating: "1 a.b@c.d ", count: 100_000), steps: &steps)
        #expect(steps <= 4 * screen.detectors.count * 1_000)
    }

    @Test("The steps of one screening add to the count it's given")
    func stepsAdd() throws {
        let screen = try TextScreen(detectors: [.digits(id: "number", class: "contact")])
        var steps = 0
        _ = screen.findings(in: "call 12345678", steps: &steps)
        let once = steps
        _ = screen.findings(in: "call 12345678", steps: &steps)
        #expect(once > 0)
        #expect(steps == 2 * once)
    }
}

/// The default screen, for contact details.
extension TextScreenTests {
    // MARK: Contact details

    @Test("The contact details screen finds a run of eight digits, and not one of seven")
    func contactDetailsDigits() {
        #expect(TextScreen.contactDetails.found(in: "call 12345678 now") == [Found("number", "contact", "12345678")])
        #expect(TextScreen.contactDetails.found(in: "call 1234567 now").isEmpty)
        #expect(TextScreen.contactDetails.found(in: "call (1234) 5678 now").isEmpty, "a bracket and a space end a run")
    }

    @Test("The contact details screen reads no country's numbers: any first digit, and no prefix", arguments: 0...9)
    func contactDetailsIsNeutral(_ first: Int) {
        let number = "\(first)2 34 56 78"
        #expect(TextScreen.contactDetails.found(in: "+\(number)") == [Found("number", "contact", number)])
    }

    @Test("The contact details screen finds email addresses and links")
    func contactDetailsEmailAndLinks() {
        #expect(TextScreen.contactDetails.found(in: "name@example.com") == [
            Found("email", "contact", "name@example.com"), Found("links", "contact", "example.com")
        ])
        #expect(TextScreen.contactDetails.found(in: "see https://example.zz/page or Example.Org.") == [
            Found("links", "contact", "https://example.zz"), Found("links", "contact", "Example.Org")
        ])
        #expect(TextScreen.contactDetails.found(in: "see example.zz or name@example").isEmpty)
    }

    @Test("The contact details screen is one document, which an app starts its own from")
    func contactDetailsDocument() throws {
        let document = #"{"detectors":[{"class":"contact","id":"number","maxGap":1,"minRun":8,"type":"digits"},"#
            + #"{"class":"contact","id":"links","schemes":["http","https"],"tlds":["tlds"],"type":"links"},"#
            + #"{"class":"contact","id":"email","type":"email"}],"limits":{"maxFindings":100,"maxLength":20000},"#
            + #""lists":{"tlds":["com","net","org"]},"v":1}"#
        #expect(String(bytes: TextScreen.contactDetails.document(), encoding: .utf8) == document)
        let own = try TextScreen(
            detectors: TextScreen.contactDetails.detectors + [
                .digits(id: "mobile", class: "phone", minRun: 10, prefixes: ["44"], leading: [7])
            ],
            lists: TextScreen.contactDetails.lists
        )
        #expect(own.found(in: "+44 7123 456789") == [
            Found("number", "contact", "44 7123 456789"), Found("mobile", "phone", "44 7123 456789")
        ])
    }
}
