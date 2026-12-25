import Foundation
import NamusKitNostr
import Testing

/// Reports (NIP-56, kind 1984): each target in the tags NIP-56 spells, its category, and the reports that can't be
/// read.
struct ReportEventTests {
    let listing = Event.Address(kind: .classifiedListing, author: bob.publicKey, identifier: "bike")!
    let note: Event.ID
    let blobHash = String(repeating: "c", count: 64)
    let server = URL(string: "https://media.example.com")!

    init() throws {
        note = try makeEvent("bob's words", by: bob).id
    }

    /// The report as `alice` sends it, read back from its signed form and from its unsigned one.
    func roundTrips(_ report: ReportEvent) throws -> (signed: ReportEvent, rumor: ReportEvent) {
        let unsigned = report.unsigned(author: alice.publicKey, createdAt: fixedNow)
        return (try ReportEvent(parsing: unsigned.signed(with: alice)), try ReportEvent(parsing: unsigned))
    }

    /// The fields of the tags of the report as `alice` sends it.
    func tags(of report: ReportEvent) -> [[String]] {
        report.unsigned(author: alice.publicKey, createdAt: fixedNow).tags.map(\.fields)
    }

    @Test func aReportIsOfTheTablesReportKind() {
        let report = ReportEvent(target: .person(bob.publicKey), category: .spam)
        let unsigned = report.unsigned(author: alice.publicKey, createdAt: fixedNow)

        #expect(unsigned.kind == .report)
        #expect(unsigned.kind.rawValue == 1984)
        #expect(unsigned.author == alice.publicKey)
        #expect(unsigned.createdAt == fixedNow)
    }

    @Test func aPersonIsReportedInTheirPTagWithTheCategory() throws {
        let report = ReportEvent(target: .person(bob.publicKey), category: .impersonation, comment: "Not who they say")
        let (signed, rumor) = try roundTrips(report)

        #expect(tags(of: report) == [["p", bob.publicKey.hexEncodedString(), "impersonation"]])
        #expect(report.unsigned(author: alice.publicKey, createdAt: fixedNow).content == "Not who they say")
        #expect(signed == report)
        #expect(rumor == report)
    }

    @Test func anEventIsReportedInItsETagWithItsAuthorsPTag() throws {
        let report = ReportEvent(target: .event(note, author: bob.publicKey), category: .illegal)
        let (signed, rumor) = try roundTrips(report)

        #expect(tags(of: report) == [
            ["e", note.hexEncodedString(), "illegal"],
            ["p", bob.publicKey.hexEncodedString()]
        ])
        #expect(signed == report)
        #expect(rumor == report)
    }

    @Test func anAddressIsReportedInItsATagWithItsAuthorsPTag() throws {
        let report = ReportEvent(target: .address(listing), category: .spam)
        let (signed, rumor) = try roundTrips(report)

        #expect(tags(of: report) == [
            ["a", "30402:\(bob.publicKey.hexEncodedString()):bike", "spam"],
            ["p", bob.publicKey.hexEncodedString()]
        ])
        #expect(signed == report)
        #expect(rumor == report)
    }

    @Test func aBlobIsReportedInItsXTagWithTheEventThatHoldsItItsServerAndItsAuthor() throws {
        let report = ReportEvent(
            target: .blob(sha256: blobHash, holder: .event(note), server: server, author: bob.publicKey),
            category: .malware
        )
        let (signed, rumor) = try roundTrips(report)

        #expect(tags(of: report) == [
            ["x", blobHash, "malware"],
            ["e", note.hexEncodedString(), "malware"],
            ["server", "https://media.example.com"],
            ["p", bob.publicKey.hexEncodedString()]
        ])
        #expect(signed == report)
        #expect(rumor == report)
    }

    @Test func aBlobWithNoEventOrServerNamesOnlyItsHashAndAuthor() throws {
        let report = ReportEvent(
            target: .blob(sha256: blobHash, holder: nil, server: nil, author: bob.publicKey), category: .nudity
        )
        let (signed, _) = try roundTrips(report)

        #expect(tags(of: report) == [["x", blobHash, "nudity"], ["p", bob.publicKey.hexEncodedString()]])
        #expect(signed == report)
    }

    @Test func aBlobInAnAddressIsHeldByItsATag() throws {
        let report = ReportEvent(
            target: .blob(sha256: blobHash, holder: .address(listing), server: server, author: bob.publicKey),
            category: .spam
        )
        let (signed, rumor) = try roundTrips(report)

        #expect(tags(of: report) == [
            ["x", blobHash, "spam"],
            ["a", listing.tagValue, "spam"],
            ["server", "https://media.example.com"],
            ["p", bob.publicKey.hexEncodedString()]
        ])
        #expect(signed == report)
        #expect(rumor == report)
    }

    @Test func aBlobsEventHoldsItBeforeAnAddressWhichStaysATag() throws {
        let rumor = UnsignedEvent(
            author: alice.publicKey,
            kind: .report,
            tags: [
                Event.Tag("x", [blobHash, "nudity"]),
                Event.Tag("a", [listing.tagValue]),
                Event.Tag("e", [note.hexEncodedString()]),
                .publicKey(bob.publicKey)
            ],
            createdAt: fixedNow
        )

        #expect(try ReportEvent(parsing: rumor) == ReportEvent(
            target: .blob(sha256: blobHash, holder: .event(note), server: nil, author: bob.publicKey),
            category: .nudity,
            tags: [Event.Tag("a", [listing.tagValue])]
        ))
    }

    @Test func aBlobHeldByAnATagThatIsntAnAddressIsRefused() {
        let rumor = UnsignedEvent(
            author: alice.publicKey,
            kind: .report,
            tags: [Event.Tag("x", [blobHash, "spam"]), Event.Tag("a", ["not-an-address"]), .publicKey(bob.publicKey)],
            createdAt: fixedNow
        )

        #expect(throws: NostrError.malformedEvent) { try ReportEvent(parsing: rumor) }
    }

    @Test func anotherClientsReportIsRead() throws {
        // NIP-56's own example: a note reported in its `e` tag, its author's `p` without a type.
        let rumor = UnsignedEvent(
            author: alice.publicKey,
            kind: .report,
            tags: [
                Event.Tag("e", [note.hexEncodedString(), "illegal"]),
                Event.Tag("p", [bob.publicKey.hexEncodedString()])
            ],
            content: "Rude words in a reply",
            createdAt: fixedNow
        )

        let report = try ReportEvent(parsing: rumor)

        #expect(report == ReportEvent(
            target: .event(note, author: bob.publicKey), category: .illegal, comment: "Rude words in a reply"
        ))
    }

    @Test(arguments: ["harassment", "", "SPAM"])
    func aTypeNIP56DoesntNameReadsAsOther(type: String) throws {
        let rumor = UnsignedEvent(
            author: alice.publicKey, kind: .report,
            tags: [Event.Tag("p", [bob.publicKey.hexEncodedString(), type])], createdAt: fixedNow
        )

        #expect(try ReportEvent(parsing: rumor).category == .other)
    }

    @Test func aReportWithNoTypeReadsAsOther() throws {
        let rumor = UnsignedEvent(
            author: alice.publicKey, kind: .report, tags: [.publicKey(bob.publicKey)], createdAt: fixedNow
        )

        #expect(try ReportEvent(parsing: rumor) == ReportEvent(target: .person(bob.publicKey), category: .other))
    }

    @Test func everyCategoryIsWrittenAsNIP56sWord() {
        #expect(ReportEvent.Category.allCases.map(\.rawValue)
            == ["nudity", "malware", "profanity", "illegal", "spam", "impersonation", "other"])
    }

    @Test func aReportWithNoPersonIsRefused() {
        // NIP-56's blob example has no `p`; this kit requires the person every report is about.
        let rumor = UnsignedEvent(
            author: alice.publicKey, kind: .report,
            tags: [Event.Tag("x", [blobHash, "malware"]), Event.Tag("e", [note.hexEncodedString(), "malware"])],
            createdAt: fixedNow
        )

        #expect(throws: NostrError.malformedEvent) { try ReportEvent(parsing: rumor) }
    }

    @Test func anAddressOfSomeoneElseThanThePersonReportedIsRefused() {
        let rumor = UnsignedEvent(
            author: alice.publicKey, kind: .report,
            tags: [Event.Tag("a", [listing.tagValue, "spam"]), .publicKey(alice.publicKey)],
            createdAt: fixedNow
        )

        #expect(throws: NostrError.malformedEvent) { try ReportEvent(parsing: rumor) }
    }

    @Test func anEventOfAnotherKindIsntAReport() throws {
        let note = try makeEvent(tags: [.publicKey(bob.publicKey)])

        #expect(throws: NostrError.unexpectedKind(.textNote)) { try ReportEvent(parsing: note) }
    }

    @Test func anAdaptersOwnTagsPassThroughInOrder() throws {
        let own = [
            Event.Tag("reason", ["fake-item"]),
            Event.Tag("L", ["social.example.ontology"]),
            Event.Tag("l", ["NS-nud", "social.example.ontology"]),
            Event.Tag("p", [alice.publicKey.hexEncodedString()]),
            Event.Tag("report", ["r-1"])
        ]
        let report = ReportEvent(target: .event(note, author: bob.publicKey), category: .spam, tags: own)
        let (signed, rumor) = try roundTrips(report)

        #expect(Array(tags(of: report).dropFirst(2)) == own.map(\.fields))
        #expect(signed.tags == own)
        #expect(rumor == report)
    }

    @Test func anAdaptersOwnTagThatNamesATargetIsReadBackAsTheTarget() throws {
        // Bob's listing, named in an adapter's `a` tag, comes before the reported note's `e` tag in NIP-56's reading.
        let report = ReportEvent(
            target: .event(note, author: bob.publicKey), category: .spam, tags: [.address(listing)]
        )
        let (signed, rumor) = try roundTrips(report)

        let readBack = ReportEvent(
            target: .address(listing), category: .other, tags: [Event.Tag("e", [note.hexEncodedString(), "spam"])]
        )
        #expect(signed == readBack)
        #expect(rumor == readBack)

        // Alice's listing isn't the reported person's, so the report can't be read at all.
        let alices = Event.Address(kind: .classifiedListing, author: alice.publicKey, identifier: "bike")!
        let refused = ReportEvent(
            target: .event(note, author: bob.publicKey), category: .spam, tags: [.address(alices)]
        )
        #expect(throws: NostrError.malformedEvent) { try roundTrips(refused) }
    }
}
