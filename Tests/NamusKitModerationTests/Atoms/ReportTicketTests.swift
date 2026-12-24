import Foundation
import NamusKitModeration
import Testing

/// A report's ticket: its number, worked out from the report's identifier, the number as text, and the ticket and its
/// updates as written.
struct ReportTicketTests {
    typealias Number = ReportTicket.Number

    /// Report identifiers and their numbers, worked out apart from the kit: "R-", then the first 60 bits of SHA-256
    /// over the identifier's UTF-8, in Crockford's base32, in three groups of four.
    static let numbers: [(report: String, number: String)] = [
        ("a", "R-SABR-24PA-3EYW"),
        ("report-1", "R-HXPY-SYS5-60XV"),
        (String(repeating: "a", count: 128), "R-D0VC-Y4XT-RG0E"),
        ("रिपोर्ट-1", "R-YKWE-SK0J-M50W")
    ]

    @Test("A report's identifier gives the same number every time", arguments: numbers)
    func fixedNumbers(report: String, number: String) throws {
        let id = try #require(Report.ID(rawValue: report))
        #expect(Number(id).description == number)
        #expect(Number(id) == Number(id))
    }

    @Test("A number reads back from its text", arguments: numbers)
    func textRoundTrip(report: String, number: String) throws {
        let id = try #require(Report.ID(rawValue: report))
        #expect(Number(rawValue: Number(id).description) == Number(id))
        #expect(Number(rawValue: number)?.rawValue == number)
    }

    @Test("A number is read whatever its case, and without its hyphens")
    func caseAndHyphens() throws {
        let number = try #require(Number(rawValue: "R-HXPY-SYS5-60XV"))
        #expect(Number(rawValue: "r-hxpy-sys5-60xv") == number)
        #expect(Number(rawValue: "RHXPYSYS560XV") == number)
    }

    @Test("I and L read as 1, and O as 0, as people mistake them")
    func mistakenLetters() throws {
        let number = try #require(Number(rawValue: "R-1111-0000-ABCD"))
        #expect(Number(rawValue: "R-ILil-OoO0-abcd") == number)
        #expect(number.description == "R-1111-0000-ABCD")
    }

    @Test(
        "Text of the wrong length, with a letter outside the alphabet or without its prefix, isn't a number",
        arguments: [
            "", "R-", "R-HXPY-SYS5-60X", "R-HXPY-SYS5-60XVV", "R-HXPY-SYS5-60XU", "R-HXPY-SYS5-60X*",
            "HXPY-SYS5-60XV", "T-HXPY-SYS5-60XV", "R-HXPY SYS5 60XV", "R-٣XPY-SYS5-60XV"
        ]
    )
    func refused(_ text: String) {
        #expect(Number(rawValue: text) == nil)
    }

    @Test("A number is written as its text, and text that isn't one doesn't decode")
    func numberCoding() throws {
        let number = try #require(Number(rawValue: "R-HXPY-SYS5-60XV"))
        let text = try #require(String(bytes: try JSONEncoder().encode(number), encoding: .utf8))
        #expect(text == #""R-HXPY-SYS5-60XV""#)
        #expect(try JSONDecoder().decode(Number.self, from: Data(#""r-hxpy-sys5-60xv""#.utf8)) == number)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Number.self, from: Data(#""R-1""#.utf8)) }
    }

    @Test("A ticket's number is its report's")
    func ticketNumber() throws {
        let ticket = try Self.ticket()
        #expect(ticket.number == Number(ticket.id))
        #expect(ticket.number.description == "R-HXPY-SYS5-60XV")
        #expect(ticket.state == .waiting)
    }

    @Test("A ticket reads back as it was written")
    func ticketRoundTrip() throws {
        var ticket = try Self.ticket()
        ticket.state = .decided
        ticket.acknowledgedDate = Date(timeIntervalSince1970: 1_800_000_060)
        ticket.dueDate = Date(timeIntervalSince1970: 1_800_086_400)
        ticket.decision = ModerationDecision(
            outcome: .removed,
            decisionDate: Date(timeIntervalSince1970: 1_800_003_600),
            caseNumber: ticket.number
        )
        #expect(try JSONDecoder().decode(ReportTicket.self, from: try JSONEncoder().encode(ticket)) == ticket)
    }

    @Test("An update reads back as it was written, with its number as text")
    func updateCoding() throws {
        let number = try #require(Number(rawValue: "R-HXPY-SYS5-60XV"))
        let update = ReportTicket.Update(
            number: number,
            state: .acknowledged,
            date: Date(timeIntervalSince1970: 1_800_000_060),
            dueDate: Date(timeIntervalSince1970: 1_800_086_400),
            recordDigest: String(repeating: "0", count: 64)
        )
        let data = try JSONEncoder().encode(update)
        #expect(try JSONDecoder().decode(ReportTicket.Update.self, from: data) == update)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["number"] as? String == "R-HXPY-SYS5-60XV")
        #expect(object["state"] as? String == "acknowledged")
    }

    @Test("A ticket's seven states are written by name")
    func states() throws {
        #expect(ReportTicket.State.allCases.map(\.rawValue) == [
            "waiting", "sent", "acknowledged", "decided", "appealed", "closed", "failed"
        ])
        let data = try JSONEncoder().encode(ReportTicket.State.allCases)
        #expect(try JSONDecoder().decode([ReportTicket.State].self, from: data) == ReportTicket.State.allCases)
    }

    static func ticket() throws -> ReportTicket {
        ReportTicket(
            id: try #require(Report.ID(rawValue: "report-1")),
            subject: .item(try #require(ContentID(rawValue: "item-1")), owner: nil),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            filedDate: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }
}
