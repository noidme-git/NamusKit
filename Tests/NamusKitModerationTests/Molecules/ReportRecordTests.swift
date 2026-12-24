import Foundation
import NamusKitCore
import NamusKitModeration
import Testing

/// A report's record digest: SHA-256 over its canonical record, which the device keeps on the ticket and the operator
/// sends back as it recorded the report, so the person can see the operator holds what they filed.
struct ReportRecordTests {
    // MARK: The digest

    /// Each report's canonical record, written out by hand from the format, and the SHA-256 of its UTF-8 bytes as
    /// `shasum -a 256` gives it, worked out apart from the kit.
    ///
    /// `{"answers":{"links":["https://example.com/a"]},"creationDate":1800000000,`
    /// `"details":"It keeps sending the same link.","evidenceCount":2,"id":"report-1","reasonID":"spam",`
    /// `"subjectKind":"message","v":1}`
    static let messageDigest = "21e6c5cd6bf8059a4eaddaa0b0f2092ce6abe80bdd90b832f5fdb6a413d0175e"

    /// `{"answers":{"links":[]},"creationDate":1800000000,"details":"यह विज्ञापन नकली है","evidenceCount":0,`
    /// `"id":"report-2","reasonID":"scam","subjectKind":"item","v":1}`
    static let itemDigest = "ff1214f1419afcdcd61ef8387279ea9a5592b665e8b0e120073b232ab74c00ad"

    @Test("A report's digest is SHA-256 over its canonical record, in lowercase hex")
    func fixedDigests() throws {
        #expect(try Self.messageReport().recordDigest == Self.messageDigest)
        #expect(try Self.itemReport().recordDigest == Self.itemDigest)
    }

    @Test("The record holds the creation date in whole seconds, rounded down")
    func wholeSeconds() throws {
        var report = try Self.messageReport()
        report.creationDate = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(report.recordDigest == Self.messageDigest)
        report.creationDate = Date(timeIntervalSince1970: 1_800_000_001)
        #expect(report.recordDigest != Self.messageDigest)
    }

    @Test("Changing what the person filed changes the digest", arguments: Change.allCases)
    func changes(_ change: Change) throws {
        var report = try Self.messageReport()
        try change.apply(to: &report)
        #expect(report.recordDigest != Self.messageDigest)
    }

    @Test("The subject's identifiers stay out of the record: only its kind counts")
    func subjectIdentifiers() throws {
        var report = try Self.messageReport()
        report.subject = .message(
            try #require(ContentID(rawValue: "message-2")),
            in: try #require(ContentID(rawValue: "conversation-2")),
            author: try #require(PersonID(rawValue: "person-2"))
        )
        #expect(report.recordDigest == Self.messageDigest)
    }

    @Test("Not on behalf of someone else reads as not asked: the record holds isOnBehalf only when it's true")
    func notOnBehalf() throws {
        var report = try Self.messageReport()
        report.answers.isOnBehalf = nil
        #expect(report.recordDigest == Self.messageDigest)
        report.answers.isOnBehalf = true
        #expect(report.recordDigest != Self.messageDigest)
    }

    @Test("The evidence's bytes stay out of the record: only how many pieces there are counts")
    func evidenceBytes() throws {
        var report = try Self.messageReport()
        let message = try #require(ContentID(rawValue: "message-1"))
        let link = try #require(URL(string: "https://example.com/c"))
        report.evidence = [.media(id: message), .link(url: link)]
        #expect(report.recordDigest == Self.messageDigest)
        report.evidence = [.message(id: message, proof: Data(repeating: 0xFF, count: 64)), .link(url: link)]
        #expect(report.recordDigest == Self.messageDigest)
    }

    /// One change to what a person filed.
    enum Change: CaseIterable, Sendable {
        case details, contact, onBehalf, links, subject, reason, identifier, evidenceCount

        func apply(to report: inout Report) throws {
            switch self {
            case .details: report.details = "It keeps sending the same link!"
            case .contact: report.answers.contact = "a contact"
            case .onBehalf: report.answers.isOnBehalf = true
            case .links: report.answers.links.append(try #require(URL(string: "https://example.com/b")))
            case .subject: report.subject = .item(try #require(ContentID(rawValue: "message-1")), owner: nil)
            case .reason: report.reasonID = try #require(ReportCatalogue.Reason.ID(rawValue: "scam"))
            case .identifier: report.id = try #require(Report.ID(rawValue: "report-3"))
            case .evidenceCount: report.evidence.removeLast()
            }
        }
    }

    // MARK: Matching the operator's digest

    @Test("A ticket keeps its report's digest, and an update with the same one matches")
    func matches() throws {
        let report = try Self.messageReport()
        let ticket = Self.ticket(for: report)
        #expect(ticket.recordMatches(Self.update(ticket.number, digest: Self.messageDigest)) == true)
    }

    @Test("An update with another digest doesn't match")
    func differs() throws {
        let ticket = Self.ticket(for: try Self.messageReport())
        #expect(ticket.recordMatches(Self.update(ticket.number, digest: Self.itemDigest)) == false)
    }

    @Test("There's nothing to match when the update gives no digest, is another ticket's, or the ticket keeps none")
    func nothingToMatch() throws {
        let report = try Self.messageReport()
        let ticket = Self.ticket(for: report)
        #expect(ticket.recordMatches(Self.update(ticket.number, digest: nil)) == nil)
        let other = ReportTicket.Number(try #require(Report.ID(rawValue: "report-2")))
        #expect(ticket.recordMatches(Self.update(other, digest: Self.messageDigest)) == nil)
        var withoutDigest = ticket
        withoutDigest.recordDigest = nil
        #expect(withoutDigest.recordMatches(Self.update(ticket.number, digest: Self.messageDigest)) == nil)
    }

    // MARK: Fixtures

    static func messageReport() throws -> Report {
        let message = try #require(ContentID(rawValue: "message-1"))
        return Report(
            id: try #require(Report.ID(rawValue: "report-1")),
            subject: .message(
                message,
                in: try #require(ContentID(rawValue: "conversation-1")),
                author: try #require(PersonID(rawValue: "person-1"))
            ),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            details: "It keeps sending the same link.",
            answers: Report.Answers(isOnBehalf: false, links: [try #require(URL(string: "https://example.com/a"))]),
            evidence: [
                .message(id: message, proof: Data([1, 2, 3])),
                .link(url: try #require(URL(string: "https://example.com/b")))
            ],
            creationDate: Date(timeIntervalSince1970: 1_800_000_000.75)
        )
    }

    static func itemReport() throws -> Report {
        Report(
            id: try #require(Report.ID(rawValue: "report-2")),
            subject: .item(try #require(ContentID(rawValue: "item-1")), owner: nil),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "scam")),
            details: "यह विज्ञापन नकली है",
            creationDate: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    static func ticket(for report: Report) -> ReportTicket {
        ReportTicket(
            id: report.id,
            subject: report.subject,
            reasonID: report.reasonID,
            filedDate: report.creationDate,
            recordDigest: report.recordDigest
        )
    }

    static func update(_ number: ReportTicket.Number, digest: String?) -> ReportTicket.Update {
        ReportTicket.Update(
            number: number,
            state: .acknowledged,
            date: Date(timeIntervalSince1970: 1_800_000_060),
            recordDigest: digest
        )
    }
}
