import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// A report a person files: its identifier, the bounds on what they may put in it, and the report as written.
struct ReportTests {
    @Test("A report made without an identifier gets a new one each time")
    func newIdentifier() throws {
        let first = try Self.report()
        let second = try Self.report()
        #expect(first.id != second.id)
        #expect(Report.ID(rawValue: first.id.rawValue) == first.id)
    }

    @Test(
        "A report's and a reason's identifiers hold 1 to 128 bytes of UTF-8",
        arguments: ["a", String(repeating: "a", count: 128), String(repeating: "é", count: 64)]
    )
    func identifiersWithinTheirLimits(_ text: String) {
        #expect(Report.ID(rawValue: text)?.rawValue == text)
        #expect(ReportCatalogue.Reason.ID(rawValue: text)?.rawValue == text)
    }

    @Test(
        "A report's and a reason's identifiers are refused empty or over 128 bytes",
        arguments: ["", String(repeating: "a", count: 129), String(repeating: "€", count: 43)]
    )
    func identifiersPastTheirLimits(_ text: String) {
        #expect(Report.ID(rawValue: text) == nil)
        #expect(ReportCatalogue.Reason.ID(rawValue: text) == nil)
    }

    @Test("A report's JSON holds isAnonymous only when it's true, and one without it reads as not anonymous")
    func anonymityInJSON() throws {
        let named = try Self.report()
        var anonymous = named
        anonymous.isAnonymous = true

        let namedJSON = try JSONEncoder().encode(named)
        let anonymousJSON = try JSONEncoder().encode(anonymous)

        let keys = { (json: Data) in try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any]).keys }
        #expect(Set(try keys(namedJSON)) == [
            "id", "subject", "reasonID", "details", "answers", "evidence", "creationDate"
        ])
        #expect(try JSONDecoder().decode(Report.self, from: namedJSON) == named)
        #expect(try JSONDecoder().decode(Report.self, from: anonymousJSON) == anonymous)
        #expect(try JSONDecoder().decode(Report.self, from: anonymousJSON).isAnonymous)
    }

    @Test("A report at its limits is valid: 2,000 characters of details, 254 of contact, 5 links, 10 of evidence")
    func atTheLimits() throws {
        // Each joined emoji is one character of 25 bytes: the details and contact are counted as a person sees them.
        let report = try Self.report(
            details: String(repeating: SampleText.joinedEmoji, count: 2_000),
            contact: String(repeating: SampleText.joinedEmoji, count: 254),
            links: 5,
            evidence: 10
        )
        #expect(try report.validated() == report)
    }

    @Test("Details longer than 2,000 characters are refused")
    func tooMuchDetail() throws {
        let report = try Self.report(details: String(repeating: "a", count: 2_001))
        #expect(throws: ModerationError.invalidReport) { try report.validated() }
    }

    @Test("A contact longer than 254 characters, an email address's longest, is refused")
    func tooLongAContact() throws {
        let report = try Self.report(contact: String(repeating: "a", count: 255))
        #expect(throws: ModerationError.invalidReport) { try report.validated() }
    }

    @Test("More than 5 links are refused")
    func tooManyLinks() throws {
        let report = try Self.report(links: 6)
        #expect(throws: ModerationError.invalidReport) { try report.validated() }
    }

    @Test("More than 10 pieces of evidence are refused")
    func tooMuchEvidence() throws {
        let report = try Self.report(evidence: 11)
        #expect(throws: ModerationError.invalidReport) { try report.validated() }
    }

    @Test("An app's own limits are the ones applied")
    func ownLimits() throws {
        let limits = Report.Limits(
            maximumDetailsLength: 10,
            maximumContactLength: 4,
            maximumLinks: 1,
            maximumEvidence: 0
        )
        #expect(throws: ModerationError.invalidReport) {
            try Self.report(details: "eleven char").validated(limits: limits)
        }
        #expect(throws: ModerationError.invalidReport) { try Self.report(contact: "five!").validated(limits: limits) }
        #expect(throws: ModerationError.invalidReport) { try Self.report(links: 2).validated(limits: limits) }
        #expect(throws: ModerationError.invalidReport) { try Self.report(evidence: 1).validated(limits: limits) }
        #expect(throws: Never.self) {
            try Self.report(details: "ten chars.", contact: "four", links: 1).validated(limits: limits)
        }
    }

    @Test("Evidence is written by kind, with identifiers as bare text")
    func evidenceCoding() throws {
        let evidence: [Evidence] = [
            .message(id: try Self.subjectID("message-1"), proof: Data([1, 2])),
            .media(id: try Self.subjectID("hash-1")),
            .link(url: try #require(URL(string: "https://example.com/a")))
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = try #require(String(bytes: try encoder.encode(evidence), encoding: .utf8))
        let expected = #"[{"message":{"id":"message-1","proof":"AQI="}},"#
            + #"{"media":{"id":"hash-1"}},{"link":{"url":"https://example.com/a"}}]"#
        #expect(json == expected)
        #expect(try JSONDecoder().decode([Evidence].self, from: Data(json.utf8)) == evidence)
    }

    @Test("A report reads back as it was written")
    func roundTrip() throws {
        var report = try Self.report(details: SampleText.mixedDirection, links: 2, evidence: 3)
        report.answers.isOnBehalf = true
        report.answers.contact = "reach me here"
        let decoded = try JSONDecoder().decode(Report.self, from: try JSONEncoder().encode(report))
        #expect(decoded == report)
    }

    @Test("A report's identifiers are written as bare text")
    func identifiersAsText() throws {
        let report = Report(
            id: try #require(Report.ID(rawValue: "report-1")),
            subject: .item(try Self.subjectID("item-1"), owner: nil),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            creationDate: Date(timeIntervalSince1970: 0)
        )
        let object = try #require(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(report)) as? [String: Any]
        )
        #expect(object["id"] as? String == "report-1")
        #expect(object["reasonID"] as? String == "spam")
        #expect((object["subject"] as? [String: Any])?["subjectID"] as? String == "item-1")
    }

    static func report(
        details: String = "",
        contact: String? = nil,
        links: Int = 0,
        evidence: Int = 0
    ) throws -> Report {
        Report(
            subject: .item(try subjectID("item-1"), owner: nil),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            details: details,
            answers: Report.Answers(contact: contact, links: try (0..<links).map(link)),
            evidence: try (0..<evidence).map { .media(id: try subjectID("hash-\($0)")) },
            creationDate: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    static func link(_ number: Int) throws -> URL {
        try #require(URL(string: "https://example.org/\(number)"))
    }

    static func subjectID(_ text: String) throws -> ContentID {
        try #require(ContentID(rawValue: text))
    }
}
