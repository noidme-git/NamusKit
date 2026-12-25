import Foundation
import NamusKitCore
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// A report as the operator's intake reads it: a NIP-56 report (kind 1984) whose target tags name the subject in
/// Nostr's spelling, whose content is the person's details, and whose extra tags carry the rest of the report, in
/// order, as the operator needs them to work out the record digest the person keeps.
@Suite
struct ReportRumorTests {
    /// The people the samples name, each by the key the app knows them by.
    static let keys = PersonKeys(
        key: { person in
            switch person.rawValue {
            case "seller": Samples.seller.publicKey
            case "stranger": Samples.stranger.publicKey
            default: nil
            }
        },
        person: { _ in nil }
    )

    static let seller = PersonID.sample("seller")
    static let unknown = PersonID.sample("someone-the-app-has-no-key-for")
    static let messageID = Event.ID.sample(repeating: "11")
    static let photoHash = String(repeating: "ab", count: 32)

    /// Subjects no report can name on Nostr: an owner the app has no key for, or whose key isn't the address's author,
    /// and identifiers Nostr doesn't name the subject by; nil for a person whose identifier is too long for a subject.
    static let unmappableSubjects: [ReportSubject?] = [
        ReportSubject.person(unknown),
        .item(Samples.contentID(Samples.bicycle), owner: unknown),
        .item(Samples.contentID(Samples.bicycle), owner: PersonID.sample("stranger")),
        .item(.sample("listing-42"), owner: seller),
        .message(Samples.contentID(messageID), in: .sample("conversation-1"), author: unknown),
        .message(.sample("message-7"), in: .sample("conversation-1"), author: seller),
        .media(.sample(photoHash), in: nil, owner: nil),
        .media(.sample(photoHash), in: nil, owner: unknown),
        .media(.sample(photoHash.uppercased()), in: nil, owner: seller),
        .media(.sample("photo.jpg"), in: nil, owner: seller)
    ]

    /// A report of `subject`, with nothing but its reason.
    static func report(of subject: ReportSubject, details: String = "") -> Report {
        Report(
            id: .sample("report-1"), subject: subject, reasonID: .sample("scam"), details: details,
            creationDate: Samples.now
        )
    }

    /// The rumor `report` makes, authored by the stranger as its reporter.
    static func rumor(_ report: Report, category: ReportEvent.Category = .spam) throws -> UnsignedEvent {
        try report.reportEvent(category: category, keys: keys)
            .unsigned(author: Samples.stranger.publicKey, createdAt: report.creationDate)
    }

    /// The tags before the extra ones: those naming the subject.
    static func targetTags(_ rumor: UnsignedEvent) -> [Event.Tag] {
        Array(rumor.tags.prefix { $0.name != "reason" })
    }

    @Test("A person is named by their key in a p tag, with the category")
    func aPerson() throws {
        let subject = try #require(ReportSubject.person(Self.seller))

        let rumor = try Self.rumor(Self.report(of: subject), category: .impersonation)

        #expect(rumor.kind == .report)
        #expect(Self.targetTags(rumor) == [
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString(), "impersonation"])
        ])
    }

    @Test("An item is named by its address in an a tag, then its owner's key in a p tag")
    func anItem() throws {
        let subject = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: Self.seller)

        let rumor = try Self.rumor(Self.report(of: subject))

        #expect(Self.targetTags(rumor) == [
            Event.Tag("a", [Samples.bicycle.tagValue, "spam"]),
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("An item whose owner isn't known is named by its address, whose author the p tag names")
    func anItemWithoutItsOwner() throws {
        let subject = ReportSubject.item(Samples.contentID(Samples.bicycle), owner: nil)

        let rumor = try Self.rumor(Self.report(of: subject))

        #expect(Self.targetTags(rumor).last == Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()]))
    }

    @Test("A message is named by its event ID in an e tag, then its author's key in a p tag")
    func aMessage() throws {
        let subject = ReportSubject.message(
            Samples.contentID(Self.messageID), in: .sample("conversation-1"), author: Self.seller
        )

        let rumor = try Self.rumor(Self.report(of: subject), category: .profanity)

        #expect(Self.targetTags(rumor) == [
            Event.Tag("e", [Self.messageID.hexEncodedString(), "profanity"]),
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("A photo is named by its hash in an x tag, the event that holds it in an e tag, then its owner's p tag")
    func aPhoto() throws {
        let subject = ReportSubject.media(
            .sample(Self.photoHash), in: Samples.contentID(Self.messageID), owner: Self.seller
        )

        let rumor = try Self.rumor(Self.report(of: subject), category: .nudity)

        #expect(Self.targetTags(rumor) == [
            Event.Tag("x", [Self.photoHash, "nudity"]),
            Event.Tag("e", [Self.messageID.hexEncodedString(), "nudity"]),
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("A photo on an item is named by its hash in an x tag, the item that holds it in an a tag, then its owner")
    func aPhotoOnAnItem() throws {
        let subject = ReportSubject.media(
            .sample(Self.photoHash), in: Samples.contentID(Samples.bicycle), owner: Self.seller
        )

        let rumor = try Self.rumor(Self.report(of: subject), category: .nudity)

        #expect(Self.targetTags(rumor) == [
            Event.Tag("x", [Self.photoHash, "nudity"]),
            Event.Tag("a", [Samples.bicycle.tagValue, "nudity"]),
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("A photo where nothing Nostr names holds it, kept at a URL, is named by its hash and that URL as its server")
    func aPhotoAndItsURL() throws {
        let url = try #require(URL(string: "https://media.example.com/\(Self.photoHash).jpg"))
        let subject = ReportSubject.media(
            .sample(Self.photoHash), in: .sample("listing-42"), owner: Self.seller, url: url
        )

        let rumor = try Self.rumor(Self.report(of: subject), category: .nudity)

        #expect(Self.targetTags(rumor) == [
            Event.Tag("x", [Self.photoHash, "nudity"]),
            Event.Tag("server", [url.absoluteString]),
            Event.Tag("p", [Samples.seller.publicKey.hexEncodedString()])
        ])
    }

    @Test("The content is the person's details, and the date the report's")
    func theDetailsAndTheDate() throws {
        let subject = try #require(ReportSubject.person(Self.seller))

        let rumor = try Self.rumor(Self.report(of: subject, details: "Asked me to pay outside the app"))

        #expect(rumor.content == "Asked me to pay outside the app")
        #expect(rumor.createdAt == Samples.now)
    }

    @Test("The extra tags carry the reason, the report, and the answers and evidence, in order")
    func theExtraTags() throws {
        let subject = try #require(ReportSubject.person(Self.seller))
        let proof = Data([0x01, 0x02, 0xFE])
        var report = Self.report(of: subject)
        report.answers = Report.Answers(
            isOnBehalf: true,
            contact: "reach.me@example.com",
            links: [URL(string: "https://example.com/a")!, URL(string: "https://example.com/b")!]
        )
        report.evidence = [
            .message(id: Samples.contentID(Self.messageID), proof: proof),
            .media(id: .sample(Self.photoHash)),
            .link(url: URL(string: "https://example.com/c")!)
        ]

        let rumor = try Self.rumor(report)

        #expect(Array(rumor.tags.drop { $0.name != "reason" }) == [
            Event.Tag("reason", ["scam"]),
            Event.Tag("report", ["report-1"]),
            Event.Tag("on-behalf", ["true"]),
            Event.Tag("contact", ["reach.me@example.com"]),
            Event.Tag("link", ["https://example.com/a"]),
            Event.Tag("link", ["https://example.com/b"]),
            Event.Tag("evidence", ["message", Self.messageID.hexEncodedString(), proof.base64EncodedString()]),
            Event.Tag("evidence", ["media", Self.photoHash]),
            Event.Tag("evidence", ["link", "https://example.com/c"])
        ])
    }

    @Test("A report not on someone's behalf, with no contact, links or evidence, carries only its reason and its ID")
    func onlyTheReasonAndTheReport() throws {
        let subject = try #require(ReportSubject.person(Self.seller))
        var report = Self.report(of: subject)
        report.answers = Report.Answers(isOnBehalf: false)

        let rumor = try Self.rumor(report)

        #expect(Array(rumor.tags.drop { $0.name != "reason" }) == [
            Event.Tag("reason", ["scam"]),
            Event.Tag("report", ["report-1"])
        ])
    }

    @Test("The operator reads the rumor back as the same NIP-56 report, its extra tags kept in order")
    func theOperatorReadsItBack() throws {
        let subject = ReportSubject.message(
            Samples.contentID(Self.messageID), in: .sample("conversation-1"), author: Self.seller
        )
        let rumor = try Self.rumor(Self.report(of: subject, details: "Threats"), category: .profanity)

        let read = try ReportEvent(parsing: rumor)

        #expect(read.target == .event(Self.messageID, author: Samples.seller.publicKey))
        #expect(read.category == .profanity)
        #expect(read.comment == "Threats")
        #expect(read.tags == [Event.Tag("reason", ["scam"]), Event.Tag("report", ["report-1"])])
    }

    @Test(
        "A subject whose owner has no key, or whose identifier Nostr doesn't name it by, is refused",
        arguments: ReportRumorTests.unmappableSubjects
    )
    func anUnmappableSubjectIsRefused(subject: ReportSubject?) throws {
        let subject = try #require(subject)

        #expect(throws: ModerationError.refused) {
            try Self.report(of: subject).reportEvent(category: .spam, keys: Self.keys)
        }
    }
}

extension Event.ID {
    /// The ID whose 32 bytes are each `byte`, written as two hex digits, for samples.
    static func sample(repeating byte: String) -> Event.ID {
        guard let id = try? Event.ID(hexEncoded: String(repeating: byte, count: 32)) else {
            preconditionFailure("\(byte) isn't a byte in two lowercase hex digits")
        }
        return id
    }
}
