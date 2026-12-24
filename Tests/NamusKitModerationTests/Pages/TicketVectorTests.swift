import Foundation
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitModeration
import Testing

/// The relay vectors' `tickets` area: what the kit makes of a report's identifier (its ticket number), of a number as a
/// person types it, of each move between two states, and of a report as recorded (its canonical record and digest), so
/// an operator's server numbers tickets, moves them and digests reports as the devices do.
///
/// Each sample holds what the format says, worked out apart from the kit; the area's file holds what the kit makes.
struct TicketVectorTests {
    // MARK: Numbers

    /// A report's identifier and its number, worked out with Python's `hashlib`: "R-", then the first 60 bits of
    /// SHA-256 over the identifier's UTF-8, in Crockford's base32. Nil for an identifier no report may have.
    struct NumberSample: Sendable, CustomTestStringConvertible {
        let name: String
        let reportID: String
        let number: String?

        var testDescription: String { name }
    }

    static let numberSamples = [
        NumberSample(name: "number-ascii-1-byte", reportID: "a", number: "R-SABR-24PA-3EYW"),
        NumberSample(name: "number-ascii-word", reportID: "report-1", number: "R-HXPY-SYS5-60XV"),
        NumberSample(
            name: "number-ascii-uuid",
            reportID: "3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            number: "R-9KHF-TR9Q-GHM3"
        ),
        NumberSample(
            name: "number-ascii-128-bytes",
            reportID: String(repeating: "a", count: 128),
            number: "R-D0VC-Y4XT-RG0E"
        ),
        NumberSample(name: "number-non-ascii-2-bytes", reportID: "\u{E9}", number: "R-9ACN-AZJ0-6F1N"),
        NumberSample(
            name: "number-non-ascii-accent-typed-in-two-parts",
            reportID: "e\u{301}",
            number: "R-QW97-CYRF-59BB"
        ),
        NumberSample(
            name: "number-non-ascii-128-bytes",
            reportID: String(repeating: "\u{E9}", count: 64),
            number: "R-GHC3-DNZ6-G3F9"
        ),
        NumberSample(
            name: "number-non-ascii-devanagari",
            reportID: "\u{0930}\u{093F}\u{092A}\u{094B}\u{0930}\u{094D}\u{091F}-1",
            number: "R-YKWE-SK0J-M50W"
        ),
        NumberSample(name: "number-non-ascii-emoji", reportID: "\u{1F6B2}-7", number: "R-12PK-DWPX-V5XT"),
        NumberSample(name: "number-refused-empty", reportID: "", number: nil),
        NumberSample(name: "number-refused-129-bytes", reportID: String(repeating: "a", count: 129), number: nil),
        NumberSample(
            name: "number-refused-non-ascii-129-bytes",
            reportID: String(repeating: "\u{E9}", count: 64) + "a",
            number: nil
        )
    ]

    @Test("A report's identifier gives its number, as the format says", arguments: numberSamples)
    func numbers(_ sample: NumberSample) {
        #expect(Self.number(of: sample.reportID) == sample.number)
    }

    /// Text a person types and the number it reads as; nil for text that isn't a number. From ReportTicketTests.
    struct ReadingSample: Sendable {
        let name: String
        let text: String
        let number: String?

        init(_ name: String, _ text: String, _ number: String?) {
            self.name = name
            self.text = text
            self.number = number
        }
    }

    static let readingSamples: [ReadingSample] = [
        ReadingSample("reading-as-written", "R-HXPY-SYS5-60XV", "R-HXPY-SYS5-60XV"),
        ReadingSample("reading-lowercase", "r-hxpy-sys5-60xv", "R-HXPY-SYS5-60XV"),
        ReadingSample("reading-without-hyphens", "RHXPYSYS560XV", "R-HXPY-SYS5-60XV"),
        ReadingSample("reading-hyphens-anywhere", "R-HX-PYSY-S560-XV", "R-HXPY-SYS5-60XV"),
        ReadingSample("reading-i-and-l-as-1-and-o-as-0", "R-ILil-OoO0-abcd", "R-1111-0000-ABCD"),
        ReadingSample("reading-refused-empty", "", nil),
        ReadingSample("reading-refused-prefix-only", "R-", nil),
        ReadingSample("reading-refused-too-short", "R-HXPY-SYS5-60X", nil),
        ReadingSample("reading-refused-too-long", "R-HXPY-SYS5-60XVV", nil),
        ReadingSample("reading-refused-u", "R-HXPY-SYS5-60XU", nil),
        ReadingSample("reading-refused-symbol", "R-HXPY-SYS5-60X*", nil),
        ReadingSample("reading-refused-no-prefix", "HXPY-SYS5-60XV", nil),
        ReadingSample("reading-refused-other-prefix", "T-HXPY-SYS5-60XV", nil),
        ReadingSample("reading-refused-spaces", "R-HXPY SYS5 60XV", nil),
        ReadingSample("reading-refused-arabic-indic-digit", "R-\u{663}XPY-SYS5-60XV", nil)
    ]

    @Test("Text reads as a number, as a person may type it")
    func readings() {
        for sample in Self.readingSamples {
            #expect(ReportTicket.Number(rawValue: sample.text)?.rawValue == sample.number, "\(sample.name)")
        }
    }

    // MARK: Record digests

    /// A report and its record's digest, worked out with Python's `hashlib` over the record written out by hand with
    /// `json.dumps(sort_keys=True, separators=(",", ":"), ensure_ascii=False)`.
    struct DigestSample {
        let name: String
        let report: Report
        let digest: String
    }

    @Test("A report's record gives its digest, as the format says")
    func digests() throws {
        for sample in try Self.digestSamples() {
            #expect(sample.report.recordDigest == sample.digest, "\(sample.name)")
        }
    }

    // MARK: The area

    @Test func theTicketsAreaIsWhatTheKitMakes() throws {
        let numbers = Self.numberSamples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: Input(rule: "number", reportID: sample.reportID),
                expect: Expect(number: .some(Self.number(of: sample.reportID)))
            )
        }
        let readings = Self.readingSamples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: Input(rule: "reading", text: sample.text),
                expect: Expect(number: .some(ReportTicket.Number(rawValue: sample.text)?.rawValue))
            )
        }
        let moves = ReportTicketStateTests.everyPair.map { move in
            RelayVectors.Case(
                "move-\(move.from.rawValue)-to-\(move.next.rawValue)",
                input: Input(rule: "move", from: move.from.rawValue, to: move.next.rawValue),
                expect: Expect(allowed: move.from.canMove(to: move.next))
            )
        }
        let digests = try Self.digestSamples().map { sample throws in
            RelayVectors.Case(
                sample.name,
                input: Input(rule: "digest", report: ReportInput(sample.report)),
                expect: Expect(
                    record: try #require(String(bytes: sample.report.record, encoding: .utf8)),
                    digest: sample.report.recordDigest
                )
            )
        }
        try RelayVectors.check(area: "tickets", numbers + readings + moves + digests)
    }

    // MARK: Fixtures

    static func number(of reportID: String) -> String? {
        Report.ID(rawValue: reportID).map { ReportTicket.Number($0).rawValue }
    }

    // swiftlint:disable:next function_body_length
    static func digestSamples() throws -> [DigestSample] {
        let messageReport = try ReportRecordTests.messageReport()
        var differentProof = messageReport
        differentProof.evidence[0] = .message(id: try id("message-1"), proof: Data(repeating: 0xFF, count: 64))
        var otherIdentifiers = messageReport
        otherIdentifiers.subject = .message(
            try id("message-2"),
            in: try id("conversation-2"),
            author: try #require(PersonID(rawValue: "person-2"))
        )
        var notAsked = messageReport
        notAsked.answers.isOnBehalf = nil
        let person = try #require(PersonID(rawValue: "person-2"))
        let noDetails = Report(
            id: try reportID("report-3"),
            subject: try #require(ReportSubject.person(person)),
            reasonID: try reasonID("impersonation"),
            creationDate: Date(timeIntervalSince1970: 1_800_000_300)
        )
        var fractionOfASecond = noDetails
        fractionOfASecond.creationDate = Date(timeIntervalSince1970: 1_800_000_300.999)
        let onBehalf = Report(
            id: try reportID("report-4"),
            subject: .media(
                try id("photo-hash-1"),
                in: try id("item-2"),
                owner: try #require(PersonID(rawValue: "person-3"))
            ),
            reasonID: try reasonID("copyright"),
            details: "This photo is mine.",
            answers: Report.Answers(
                isOnBehalf: true,
                contact: "a contact",
                links: [try url("https://example.com/a"), try url("https://example.org/b?c=d&e=f")]
            ),
            evidence: [.media(id: try id("photo-hash-1"))],
            creationDate: Date(timeIntervalSince1970: 1_800_000_600)
        )
        let item = { (identifier: String, details: String, seconds: TimeInterval) throws -> Report in
            Report(
                id: try reportID(identifier),
                subject: .item(try id("item-1"), owner: nil),
                reasonID: try reasonID("spam"),
                details: details,
                creationDate: Date(timeIntervalSince1970: seconds)
            )
        }
        return [
            DigestSample(
                name: "digest-message-with-answers-and-evidence",
                report: messageReport,
                digest: ReportRecordTests.messageDigest
            ),
            DigestSample(
                name: "digest-evidence-bytes-stay-out",
                report: differentProof,
                digest: ReportRecordTests.messageDigest
            ),
            DigestSample(
                name: "digest-subject-identifiers-stay-out",
                report: otherIdentifiers,
                digest: ReportRecordTests.messageDigest
            ),
            DigestSample(
                name: "digest-not-on-behalf-reads-as-not-asked",
                report: notAsked,
                digest: ReportRecordTests.messageDigest
            ),
            DigestSample(
                name: "digest-item-with-devanagari-details",
                report: try ReportRecordTests.itemReport(),
                digest: ReportRecordTests.itemDigest
            ),
            DigestSample(
                name: "digest-person-with-no-details",
                report: noDetails,
                digest: "271897db2ac9d2cf92b66ad089fe46430b8a642e2489bf0c8d9d43b563abb9ad"
            ),
            DigestSample(
                name: "digest-fraction-of-a-second-rounds-down",
                report: fractionOfASecond,
                digest: "271897db2ac9d2cf92b66ad089fe46430b8a642e2489bf0c8d9d43b563abb9ad"
            ),
            DigestSample(
                name: "digest-media-in-an-item-on-behalf-with-contact",
                report: onBehalf,
                digest: "911734e019b6bb1b06ecc10c4449acb8eea07c2c93aa92df2de67029eb00622a"
            ),
            DigestSample(
                name: "digest-accent-as-one-character",
                report: try item("report-5", "Caf\u{E9}", 1_800_000_000),
                digest: "2c5f8a36938e335422b1a808028084180335614a8e98d3a35b81d79392a05d54"
            ),
            DigestSample(
                name: "digest-accent-typed-in-two-parts",
                report: try item("report-5", "Cafe\u{301}", 1_800_000_000),
                digest: "073f008f3e629ebd4cbde3cfccb526a90353a27043d5400afdd47b43954528ea"
            ),
            DigestSample(
                name: "digest-characters-json-escapes",
                report: try item(
                    "report-6",
                    "Line one\nTab\there \"quoted\" back\\slash /slash \u{1}",
                    1_800_000_000
                ),
                digest: "9e69961169a334f880cf88db6b204f368a0d11af141e08b401c38d3e8d7ec309"
            ),
            DigestSample(
                name: "digest-date-before-1970-is-0",
                report: try item("report-7", "", -5),
                digest: "d91dc2dc9d9c4b678762abcd6f5e90cc24d225096279dffe824bd47e56d4a114"
            )
        ]
    }
}

extension TicketVectorTests {
    static func id(_ text: String) throws -> ContentID {
        try #require(ContentID(rawValue: text))
    }

    static func reportID(_ text: String) throws -> Report.ID {
        try #require(Report.ID(rawValue: text))
    }

    static func reasonID(_ text: String) throws -> ReportCatalogue.Reason.ID {
        try #require(ReportCatalogue.Reason.ID(rawValue: text))
    }

    static func url(_ text: String) throws -> URL {
        try #require(URL(string: text))
    }
}

extension TicketVectorTests {
    /// A case's input: the rule it checks, and what that rule takes.
    struct Input: Encodable, Sendable {
        let rule: String
        var reportID: String?
        var text: String?
        var from: String?
        var to: String? // swiftlint:disable:this identifier_name - the vectors' word for the state moved to
        var report: ReportInput?
    }

    /// What the kit makes: a number (null when there's none), whether a move is allowed, or a record and its digest.
    struct Expect: Encodable, Sendable {
        /// Set for numbers and readings, where it may hold nil, written as `null`.
        var number: String??
        var allowed: Bool?
        var record: String?
        var digest: String?

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            if let number {
                try container.encode(number, forKey: .number)
            }
            try container.encodeIfPresent(allowed, forKey: .allowed)
            try container.encodeIfPresent(record, forKey: .record)
            try container.encodeIfPresent(digest, forKey: .digest)
        }

        private enum CodingKeys: String, CodingKey { // swiftlint:disable:this nesting - Expect's own coding keys
            case number, allowed, record, digest
        }
    }

    /// A report as a case gives it: its fields, its creation date in seconds since 1970 as the device keeps it, and
    /// its evidence by kind.
    struct ReportInput: Encodable, Sendable {
        let id: String
        let subject: SubjectInput
        let reasonID: String
        let details: String
        let answers: AnswersInput
        let creationDate: Double
        let evidence: [EvidenceInput]

        init(_ report: Report) {
            id = report.id.rawValue
            subject = SubjectInput(
                kind: report.subject.kind.rawValue,
                subjectID: report.subject.subjectID.rawValue,
                owner: report.subject.owner?.rawValue,
                context: report.subject.context?.rawValue
            )
            reasonID = report.reasonID.rawValue
            details = report.details
            answers = AnswersInput(
                isOnBehalf: report.answers.isOnBehalf,
                contact: report.answers.contact,
                links: report.answers.links.map(\.absoluteString)
            )
            creationDate = report.creationDate.timeIntervalSince1970
            evidence = report.evidence.map { piece in
                switch piece {
                case let .message(id, proof):
                    EvidenceInput(kind: "message", id: id.rawValue, proof: proof.base64EncodedString())
                case let .media(id):
                    EvidenceInput(kind: "media", id: id.rawValue)
                case let .link(url):
                    EvidenceInput(kind: "link", url: url.absoluteString)
                }
            }
        }
    }
}

extension TicketVectorTests {
    /// A report's subject as a case gives it.
    struct SubjectInput: Encodable, Sendable {
        let kind: String
        let subjectID: String
        let owner: String?
        let context: String?
    }

    /// A report's answers as a case gives them.
    struct AnswersInput: Encodable, Sendable {
        let isOnBehalf: Bool?
        let contact: String?
        let links: [String]
    }

    /// A piece of evidence as a case gives it: its kind, and its identifier and proof, or its link.
    struct EvidenceInput: Encodable, Sendable {
        let kind: String
        var id: String?
        var proof: String?
        var url: String?
    }
}
