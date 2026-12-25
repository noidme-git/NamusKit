import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `report-rumors` area: each report as the kit sends it to the operator, the rumor (NIP-56, kind
/// 1984) the operator opens from its gift wrap, and what the operator's intake reads from it: the report's identifier,
/// ticket number and reason, its NIP-56 category, its subject in Nostr's names, the person's details, answers and
/// evidence, and the record digest the operator sends back on the ticket's updates. Each subject, and each extra tag,
/// has a case.
///
/// What a case expects is written from the report as the person filed it, never read back from the rumor, so the file
/// holds what the operator must find there.
struct ReportRumorVectorTests {
    /// A report, and the category its reason sends it under.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let report: Report
        let category: ReportEvent.Category

        var testDescription: String { name }
    }

    /// The person who reports.
    static let reporter = PrivateKey(testSeed: "reporter")
    /// The person reported, whom the app knows as "seller".
    static let seller = Samples.seller.publicKey
    /// The app's people: only the seller has a key.
    static let keys = PersonKeys(key: { $0.rawValue == "seller" ? seller : nil }, person: { _ in nil })

    static let sellerID = PersonID.sample("seller")
    static let message = Event.ID.sample(repeating: "3c")
    static let photo = String(repeating: "9f", count: 32)
    /// Where the photo is kept.
    static let photoURL = URL(string: "https://media.example.com/\(photo)")
    static let date = Samples.now.addingTimeInterval(-30)

    static let samples = subjects + extras

    /// Each subject Nostr names.
    static let subjects = [
        Sample("a-person", subject: ReportSubject.person(sellerID), category: .impersonation),
        Sample("an-item", subject: .item(Samples.contentID(Samples.bicycle), owner: sellerID), category: .spam),
        Sample("an-item-with-no-owner-named", subject: .item(Samples.contentID(Samples.lamp), owner: nil)),
        Sample(
            "a-message",
            subject: .message(Samples.contentID(message), in: .sample("conversation-1"), author: sellerID),
            category: .profanity
        ),
        Sample(
            "a-photo-in-a-message",
            subject: .media(.sample(photo), in: Samples.contentID(message), owner: sellerID),
            category: .nudity
        ),
        Sample(
            "a-photo-on-an-item",
            subject: .media(.sample(photo), in: Samples.contentID(Samples.bicycle), owner: sellerID),
            category: .nudity
        ),
        Sample("a-photo-on-its-own", subject: .media(.sample(photo), in: .sample("listing-42"), owner: sellerID)),
        Sample(
            "a-photo-and-the-url-its-kept-at",
            subject: .media(.sample(photo), in: nil, owner: sellerID, url: photoURL)
        )
    ]

    /// Each extra tag a report carries, alone, then all together.
    static let extras = [
        Sample("details-left-empty", details: ""),
        Sample("on-behalf-of-someone-else", answers: Report.Answers(isOnBehalf: true)),
        Sample("not-on-behalf-said-as-false", answers: Report.Answers(isOnBehalf: false)),
        Sample("a-contact", answers: Report.Answers(contact: "reach me at the front desk")),
        Sample("two-links", answers: Report.Answers(links: [
            URL(string: "https://example.com/first")!, URL(string: "https://example.org/second?page=2")!
        ])),
        Sample("evidence-a-message", evidence: [.message(id: .sample("message-7"), proof: Data("sealed".utf8))]),
        Sample("evidence-a-photo", evidence: [.media(id: .sample(photo))]),
        Sample("evidence-a-link", evidence: [.link(url: URL(string: "https://example.net/post/9")!)]),
        Sample(
            "everything-together",
            details: "Asked me to pay outside the app, twice",
            answers: Report.Answers(
                isOnBehalf: true, contact: "the front desk", links: [URL(string: "https://example.com/first")!]
            ),
            evidence: [
                .message(id: .sample("message-7"), proof: Data([0, 1, 2, 250, 251, 252])),
                .media(id: .sample(photo)),
                .link(url: URL(string: "https://example.net/post/9")!)
            ]
        )
    ]

    /// The rumor the kit sends for `sample`.
    static func rumor(_ sample: Sample) throws -> UnsignedEvent {
        try sample.report.reportEvent(category: sample.category, keys: keys)
            .unsigned(author: reporter.publicKey, createdAt: sample.report.creationDate)
    }

    @Test(arguments: samples)
    func eachRumorCarriesWhatTheIntakeReads(_ sample: Sample) throws {
        let rumor = try Self.rumor(sample)
        let tags = rumor.tags.map(\.fields)

        #expect(rumor.kind == .report)
        #expect(rumor.content == sample.report.details)
        #expect(rumor.createdAt == sample.report.creationDate)
        #expect(tags.contains(["reason", sample.report.reasonID.rawValue]))
        #expect(tags.contains(["report", sample.report.id.rawValue]))
        #expect(tags.contains(["on-behalf", "true"]) == (sample.report.answers.isOnBehalf == true))
        #expect(tags.filter { $0.first == "evidence" }.count == sample.report.evidence.count)
    }

    @Test func theReportRumorsAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            RelayVectors.Case(
                sample.name, input: ["rumor": try Self.rumor(sample)], expect: Expectation(sample, keys: Self.keys)
            )
        }
        try RelayVectors.check(area: "report-rumors", cases)
    }
}

extension ReportRumorVectorTests.Sample {
    /// A report of the seller's bicycle, as spam unless `category` says otherwise, with `details`, `answers` and
    /// `evidence`.
    init(
        _ name: String,
        subject: ReportSubject? = .item(Samples.contentID(Samples.bicycle), owner: .sample("seller")),
        category: ReportEvent.Category = .spam,
        details: String = "Posted the same thing many times",
        answers: Report.Answers = Report.Answers(),
        evidence: [Evidence] = []
    ) {
        guard let subject else { preconditionFailure("The sample's subject is a valid one") }
        self.name = name
        self.category = category
        report = Report(
            id: .sample("report-\(name)"),
            subject: subject,
            reasonID: .sample(category == .spam ? "scam" : "harm"),
            details: details,
            answers: answers,
            evidence: evidence,
            creationDate: ReportRumorVectorTests.date
        )
    }
}

extension ReportRumorVectorTests {
    /// What the operator's intake reads from a case's rumor: the report as the person filed it.
    struct Expectation: Encodable, Sendable {
        let report: String
        let ticket: String
        let reason: String
        let category: String
        let subject: ExpectedSubject
        let details: String
        let createdAt: Int
        var onBehalf: Bool?
        var contact: String?
        let links: [String]
        let evidence: [ExpectedEvidence]
        let digest: String

        init(_ sample: Sample, keys: PersonKeys) {
            let report = sample.report
            self.report = report.id.rawValue
            ticket = ReportTicket.Number(report.id).rawValue
            reason = report.reasonID.rawValue
            category = sample.category.rawValue
            subject = ExpectedSubject(report.subject, keys: keys)
            details = report.details
            createdAt = Int(report.creationDate.timeIntervalSince1970)
            onBehalf = report.answers.isOnBehalf == true ? true : nil
            contact = report.answers.contact
            links = report.answers.links.map(\.absoluteString)
            evidence = report.evidence.map(ExpectedEvidence.init)
            digest = report.recordDigest
        }
    }

    /// A report's subject in Nostr's names: its kind, the person it's about by their key, and what names the thing;
    /// for a photo or video, also the item's `address` or the message's `event` that holds it, and the `server` URL
    /// it's kept at.
    struct ExpectedSubject: Encodable, Sendable {
        let kind: String
        let person: String
        var address: String?
        var event: String?
        var sha256: String?
        var server: String?

        init(_ subject: ReportSubject, keys: PersonKeys) {
            kind = subject.kind.rawValue
            let ownerKey = subject.owner.flatMap(keys.key(for:))
            switch subject.kind {
            case .person:
                person = ownerKey?.hexEncodedString() ?? ""
            case .item:
                let address = Event.Address(tagValue: subject.subjectID.rawValue)
                person = (ownerKey ?? address?.author)?.hexEncodedString() ?? ""
                self.address = subject.subjectID.rawValue
            case .message:
                person = ownerKey?.hexEncodedString() ?? ""
                event = subject.subjectID.rawValue
            case .media:
                person = ownerKey?.hexEncodedString() ?? ""
                sha256 = subject.subjectID.rawValue
                if let context = subject.context, Event.Address(tagValue: context.rawValue) != nil {
                    address = context.rawValue
                } else {
                    event = subject.context.flatMap { try? Event.ID(hexEncoded: $0.rawValue) }?.hexEncodedString()
                }
                server = subject.url?.absoluteString
            }
        }
    }

    /// A piece of evidence: its kind, and the identifier, proof in base64, or link it carries.
    struct ExpectedEvidence: Encodable, Sendable {
        let kind: String
        var id: String?
        var proof: String?
        var url: String?

        init(_ evidence: Evidence) {
            switch evidence {
            case .message(let id, let proof):
                kind = "message"
                self.id = id.rawValue
                self.proof = proof.base64EncodedString()
            case .media(let id):
                kind = "media"
                self.id = id.rawValue
            case .link(let url):
                kind = "link"
                self.url = url.absoluteString
            }
        }
    }
}
