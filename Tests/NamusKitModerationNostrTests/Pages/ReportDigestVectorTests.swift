import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// The record digests of the relay vectors' `tickets` area, worked out again by the operator from the rumor alone:
/// each case's report goes through the service as the person files it, and what the operator opens from the gift wrap
/// holds everything the record is worked out over, its date the rumor's, to the whole second.
///
/// A case's subject is swapped for one of its kind that Nostr names: the record leaves the subject's identifiers out.
@Suite(.timeLimit(.minutes(1)))
struct ReportDigestVectorTests {
    /// The reasons the cases file under.
    static let catalogue = ReportCatalogue(
        version: 0,
        issuedDate: Samples.now,
        reasons: ["spam", "scam", "impersonation", "copyright"].map { id in
            ReportCatalogue.Reason(id: .sample(id), title: id)
        }
    )

    @Test("The operator works out each case's digest from the report's rumor, as the person's device does")
    func theRumorHoldsWhatTheDigestCovers() async throws {
        let cases = try Self.digestCases()
        try #require(cases.isEmpty == false)
        for vector in cases {
            #expect(vector.report.recordDigest == vector.digest, "\(vector.name)")
            let harness = ReportHarness(catalogue: Self.catalogue)
            let filing = try await harness.file(vector.report, on: try await harness.open())
            #expect(try filing.update().state == .sent, "\(vector.name)")
            let rumor = try await ReportHarness.rumor(in: try #require(filing.events.first))

            let read = try Self.reportRead(from: rumor)

            #expect(read.recordDigest == vector.digest, "\(vector.name)")
        }
    }
}

extension ReportDigestVectorTests {
    /// A `digest` case of the `tickets` area: its report, its subject one Nostr names, and the digest it expects.
    struct DigestCase {
        let name: String
        let report: Report
        let digest: String
    }

    /// The `digest` cases of the committed `tickets` area, in order.
    static func digestCases() throws -> [DigestCase] {
        let file = PublicTypes.root.appending(path: "relay-vectors").appending(path: "tickets.json")
        let decoder = JSONDecoder()
        return try Data(contentsOf: file).split(separator: UInt8(ascii: "\n")).compactMap { line in
            let vector = try decoder.decode(Line.self, from: Data(line))
            guard vector.input.rule == "digest", let report = vector.input.report else { return nil }
            let digest = try #require(vector.expect.digest, "\(vector.name)")
            return DigestCase(name: vector.name, report: try report.report(), digest: digest)
        }
    }

    /// The report the operator's intake reads from `rumor`, as far as its record goes: the identifier, reason, details,
    /// answers and evidence from its tags and content, the subject from its target by Nostr's names, and the date from
    /// the rumor's own.
    static func reportRead(from rumor: UnsignedEvent) throws -> Report {
        let event = try ReportEvent(parsing: rumor)
        let fields = { (name: String) in event.tags.filter { $0.name == name }.map(\.values) }
        return Report(
            id: try #require(fields("report").first?.first.flatMap(Report.ID.init(rawValue:))),
            subject: try subject(of: event.target),
            reasonID: try #require(fields("reason").first?.first.flatMap(ReportCatalogue.Reason.ID.init(rawValue:))),
            details: event.comment,
            answers: Report.Answers(
                isOnBehalf: fields("on-behalf").first == ["true"] ? true : nil,
                contact: fields("contact").first?.first,
                links: try fields("link").map { try #require($0.first.flatMap(URL.init(string:))) }
            ),
            evidence: try fields("evidence").map(evidence(in:)),
            creationDate: rumor.createdAt
        )
    }

    /// The subject a report's target names, by Nostr's names: what a message sits in isn't sent.
    private static func subject(of target: ReportEvent.Target) throws -> ReportSubject {
        let owner = target.person.hexEncodedString()
        let named: [String: String] = switch target {
        case .person: ["kind": "person", "subjectID": owner]
        case .address(let address): ["kind": "item", "subjectID": address.tagValue]
        case .event(let id, _): ["kind": "message", "subjectID": id.hexEncodedString()]
        case .blob(let hash, _, _, _): ["kind": "media", "subjectID": hash]
        }
        let json = try JSONEncoder().encode(named.merging(["owner": owner]) { kept, _ in kept })
        return try JSONDecoder().decode(ReportSubject.self, from: json)
    }

    /// The evidence an `evidence` tag's values name.
    private static func evidence(in values: [String]) throws -> Evidence {
        switch values.first ?? "" {
        case "message":
            .message(
                id: try #require(values.dropFirst().first.flatMap(ContentID.init(rawValue:))),
                proof: try #require(values.dropFirst(2).first.flatMap { Data(base64Encoded: $0) })
            )
        case "media":
            .media(id: try #require(values.dropFirst().first.flatMap(ContentID.init(rawValue:))))
        default:
            .link(url: try #require(values.dropFirst().first.flatMap(URL.init(string:))))
        }
    }
}

extension ReportDigestVectorTests {
    /// One line of the area, as far as a `digest` case goes.
    private struct Line: Decodable {
        let name: String
        let input: Input
        let expect: Expect
    }

    private struct Input: Decodable {
        let rule: String
        let report: VectorReport?
    }

    private struct Expect: Decodable {
        let digest: String?
    }

    /// A case's report, as the area writes it.
    private struct VectorReport: Decodable {
        let id: String
        let subject: VectorSubject
        let reasonID: String
        let details: String
        let answers: VectorAnswers
        let creationDate: Double
        let evidence: [VectorEvidence]

        /// The report, its subject swapped for one of its kind that Nostr names.
        func report() throws -> Report {
            Report(
                id: try #require(Report.ID(rawValue: id)),
                subject: try subject.namedOnNostr(),
                reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: reasonID)),
                details: details,
                answers: Report.Answers(
                    isOnBehalf: answers.isOnBehalf,
                    contact: answers.contact,
                    links: try answers.links.map { try #require(URL(string: $0)) }
                ),
                evidence: try evidence.map { try $0.evidence() },
                creationDate: Date(timeIntervalSince1970: creationDate)
            )
        }
    }

    private struct VectorSubject: Decodable {
        let kind: String

        /// A subject of this one's kind, by the seller, that a report names on Nostr.
        func namedOnNostr() throws -> ReportSubject {
            let seller = PersonID.sample("seller")
            let message = Samples.contentID(Event.ID.sample(repeating: "3c"))
            return switch try #require(ReportSubject.Kind(rawValue: kind)) {
            case .person: try #require(ReportSubject.person(seller))
            case .item: .item(Samples.contentID(Samples.bicycle), owner: seller)
            case .message: .message(message, in: .sample("conversation-1"), author: seller)
            case .media: .media(.sample(String(repeating: "9f", count: 32)), in: message, owner: seller)
            }
        }
    }

    private struct VectorAnswers: Decodable {
        let isOnBehalf: Bool?
        let contact: String?
        let links: [String]
    }

    private struct VectorEvidence: Decodable {
        let kind: String
        let id: String?
        let proof: String?
        let url: String?

        func evidence() throws -> Evidence {
            switch kind {
            case "message":
                .message(
                    id: try #require(id.flatMap(ContentID.init(rawValue:))),
                    proof: try #require(proof.flatMap { Data(base64Encoded: $0) })
                )
            case "media":
                .media(id: try #require(id.flatMap(ContentID.init(rawValue:))))
            default:
                .link(url: try #require(url.flatMap(URL.init(string:))))
            }
        }
    }
}
