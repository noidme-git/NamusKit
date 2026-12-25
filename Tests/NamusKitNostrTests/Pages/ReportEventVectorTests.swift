import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `reports` area: reports (NIP-56) as the kit writes them, for each target and category, and as
/// it reads the ones other clients write, the refused ones too, so a relay reads reports as the kits do. Each sample
/// holds what NIP-56 says its event reads as, and the area's committed file holds what the kit reads.
struct ReportEventVectorTests {
    /// A report's event and what it reads as.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let event: UnsignedEvent
        let reading: Result<ReportEvent, NostrError>

        var testDescription: String { name }

        /// A report the kit writes, which reads back as itself.
        init(_ name: String, writing report: ReportEvent) {
            self.name = name
            event = report.unsigned(author: VectorEvents.reporter.publicKey, createdAt: VectorEvents.date)
            reading = .success(report)
        }

        /// An event of `kind` with `tags`, as another client may write it, and what it reads as.
        init(_ name: String, kind: Event.Kind = .report, tags: [[String]], reading: Result<ReportEvent, NostrError>) {
            self.name = name
            let tags = tags.map { Event.Tag($0[0], Array($0.dropFirst())) }
            event = UnsignedEvent(
                author: VectorEvents.reporter.publicKey, kind: kind, tags: tags, createdAt: VectorEvents.date
            )
            self.reading = reading
        }
    }

    static let member = VectorEvents.member.publicKey
    static let note = VectorEvents.note
    static let memberHex = member.hexEncodedString()
    static let reporterHex = VectorEvents.reporter.publicKey.hexEncodedString()
    static let noteHex = VectorEvents.note.hexEncodedString()
    static let listingTag = VectorEvents.listing.tagValue

    static let samples = written + fromOtherClients + refusals

    /// Each target, and every category, as the kit writes them.
    static let written = [
        Sample(
            "person-impersonation",
            writing: ReportEvent(target: .person(member), category: .impersonation, comment: "Not who they say")
        ),
        Sample("event-profanity", writing: ReportEvent(target: .event(note, author: member), category: .profanity)),
        Sample("event-illegal", writing: ReportEvent(target: .event(note, author: member), category: .illegal)),
        Sample(
            "address-spam",
            writing: ReportEvent(target: .address(VectorEvents.listing), category: .spam, comment: "Posted many times")
        ),
        Sample(
            "blob-with-its-event-and-server-nudity",
            writing: ReportEvent(
                target: .blob(
                    sha256: VectorEvents.photo, holder: .event(note), server: VectorEvents.photoServer, author: member
                ),
                category: .nudity
            )
        ),
        Sample(
            "blob-in-an-address-with-its-server-spam",
            writing: ReportEvent(
                target: .blob(
                    sha256: VectorEvents.photo,
                    holder: .address(VectorEvents.listing),
                    server: VectorEvents.photoServer,
                    author: member
                ),
                category: .spam
            )
        ),
        Sample(
            "blob-alone-malware",
            writing: ReportEvent(
                target: .blob(sha256: VectorEvents.photo, holder: nil, server: nil, author: member), category: .malware
            )
        ),
        Sample(
            "person-other",
            writing: ReportEvent(target: .person(member), category: .other, comment: "Something else")
        ),
        Sample(
            "tags-of-the-reporters-own-follow-in-order",
            writing: ReportEvent(
                target: .event(note, author: member),
                category: .spam,
                tags: [
                    .labelNamespace("example.reasons"),
                    .label(.init(namespace: "example.reasons", value: "repeated-posts"))
                ]
            )
        )
    ]

    /// Reports as other clients may write them.
    static let fromOtherClients = [
        Sample(
            "a-type-nip-56-doesnt-name-reads-as-other",
            tags: [["p", memberHex, "fraud"]],
            reading: .success(ReportEvent(target: .person(member), category: .other))
        ),
        Sample(
            "no-type-reads-as-other",
            tags: [["p", memberHex]],
            reading: .success(ReportEvent(target: .person(member), category: .other))
        ),
        Sample(
            "the-type-in-the-p-tag-when-the-target-has-none",
            tags: [["e", noteHex], ["p", memberHex, "spam"]],
            reading: .success(ReportEvent(target: .event(note, author: member), category: .spam))
        ),
        Sample(
            "an-address-before-an-event-which-stays-a-tag",
            tags: [["e", noteHex, "spam"], ["a", listingTag, "illegal"], ["p", memberHex]],
            reading: .success(ReportEvent(
                target: .address(VectorEvents.listing),
                category: .illegal,
                tags: [Event.Tag("e", [noteHex, "spam"])]
            ))
        ),
        Sample(
            "a-blobs-event-holds-it-before-an-address-which-stays-a-tag",
            tags: [["x", VectorEvents.photo, "nudity"], ["a", listingTag], ["e", noteHex], ["p", memberHex]],
            reading: .success(ReportEvent(
                target: .blob(sha256: VectorEvents.photo, holder: .event(note), server: nil, author: member),
                category: .nudity,
                tags: [Event.Tag("a", [listingTag])]
            ))
        ),
        Sample(
            "the-first-p-tag-is-the-person-and-a-second-stays-a-tag",
            tags: [["p", memberHex, "spam"], ["p", VectorEvents.moderator.publicKey.hexEncodedString()]],
            reading: .success(ReportEvent(
                target: .person(member),
                category: .spam,
                tags: [.publicKey(VectorEvents.moderator.publicKey)]
            ))
        )
    ]

    /// Reports the kit refuses, and why.
    static let refusals = [
        Sample("no-p-tag", tags: [["e", noteHex, "spam"]], reading: .failure(.malformedEvent)),
        Sample(
            "an-address-of-someone-other-than-the-p-tags-person",
            tags: [["a", "30402:\(reporterHex):bicycle", "spam"], ["p", memberHex]],
            reading: .failure(.malformedEvent)
        ),
        Sample(
            "an-a-tag-that-isnt-an-address-before-an-event",
            tags: [["a", "not-an-address", "spam"], ["e", noteHex, "spam"], ["p", memberHex]],
            reading: .failure(.malformedEvent)
        ),
        Sample(
            "a-blob-hash-in-uppercase",
            tags: [["x", VectorEvents.photo.uppercased(), "malware"], ["p", memberHex]],
            reading: .failure(.malformedEvent)
        ),
        Sample("a-p-tag-that-isnt-a-key", tags: [["p", "not-a-key", "spam"]], reading: .failure(.invalidKey)),
        Sample(
            "an-e-tag-that-isnt-an-id",
            tags: [["e", "not-an-id", "spam"], ["p", memberHex]],
            reading: .failure(.invalidEventID)
        ),
        Sample(
            "another-kind",
            kind: .textNote,
            tags: [["p", memberHex, "spam"]],
            reading: .failure(.unexpectedKind(.textNote))
        )
    ]

    /// What the kit reads `event` as.
    static func reading(of event: Event) -> Result<ReportEvent, NostrError> {
        do {
            return .success(try ReportEvent(parsing: event))
        } catch {
            return .failure(error)
        }
    }

    @Test(arguments: samples)
    func eachSampleReadsAsNIP56Says(_ sample: Sample) throws {
        let event = try VectorEvents.signed(sample.event, by: VectorEvents.reporter)
        #expect(Self.reading(of: event) == sample.reading)
    }

    @Test func theReportsAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            let event = try VectorEvents.signed(sample.event, by: VectorEvents.reporter)
            return RelayVectors.Case(sample.name, input: ["event": event], expect: Expectation(Self.reading(of: event)))
        }
        try RelayVectors.check(area: "reports", cases)
    }
}

extension ReportEventVectorTests {
    /// A case's `expect`: the report read, or the word for why it's refused.
    struct Expectation: Encodable, Sendable {
        var report: ExpectedReport?
        var refused: String?

        init(_ reading: Result<ReportEvent, NostrError>) {
            switch reading {
            case .success(let report):
                self.report = ExpectedReport(
                    target: ExpectedTarget(report.target),
                    category: report.category.rawValue,
                    comment: report.comment,
                    tags: report.tags.map(\.fields)
                )
            case .failure(let error):
                refused = VectorEvents.refusal(error)
            }
        }
    }

    /// A report, as a relay reads it.
    struct ExpectedReport: Encodable, Sendable {
        let target: ExpectedTarget
        let category: String
        let comment: String
        let tags: [[String]]
    }

    /// What a report is about: `person`, `event`, `address` or `blob`, the person reported, and the type's own fields;
    /// a blob's `event` or `address` is what holds it.
    struct ExpectedTarget: Encodable, Sendable {
        let type: String
        let person: String
        var event: String?
        var address: String?
        var sha256: String?
        var server: String?

        init(_ target: ReportEvent.Target) {
            person = target.person.hexEncodedString()
            switch target {
            case .person:
                type = "person"
            case .event(let id, _):
                type = "event"
                event = id.hexEncodedString()
            case .address(let address):
                type = "address"
                self.address = address.tagValue
            case .blob(let hash, let holder, let server, _):
                type = "blob"
                sha256 = hash
                switch holder {
                case .event(let id):
                    event = id.hexEncodedString()
                case .address(let address):
                    self.address = address.tagValue
                case nil:
                    break
                }
                self.server = server?.absoluteString
            }
        }
    }
}
