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

    @Test("A spelled-out ending from the lists is found with the word before it")
    func spelledOutLinks() throws {
        let screen = try TextScreen(
            detectors: [.links(id: "links", class: "contact", spelledForms: ["dots.en"])],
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

    @Test("A host on the allowed list isn't found, nor a host under it, in any form", arguments: [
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
    }
}
