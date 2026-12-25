import Foundation
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The operator's word on a ticket, as a private chat message (NIP-17, kind 14) from one of its keys: any chat client
/// shows the text, and the tags carry the update the report desk applies.
@Suite
struct TicketUpdateCodingTests {
    static let coding = TicketUpdateCoding(operators: [Samples.operatorKey.publicKey])
    static let reporter = PrivateKey(testSeed: "reporter").publicKey
    static let number = ReportTicket.Number(.sample("report-1"))
    static let digest = String(repeating: "5e", count: 32)

    /// A decision with everything a decision holds: reasons, one with more words, and an appeal with its deadline and
    /// the body to go to next.
    static let decision = ModerationDecision(
        outcome: .removed,
        reasons: [
            ModerationDecision.Reason(id: "scam", title: "Asked for payment outside the app"),
            ModerationDecision.Reason(id: "repeat", title: "Posted again", details: "The third time this month")
        ],
        decisionDate: Samples.now.addingTimeInterval(-3_600),
        isAutomated: true,
        appeal: ModerationDecision.Appeal(
            deadlineDate: Samples.now.addingTimeInterval(14 * 86_400),
            state: .open,
            outsideRoute: URL(string: "https://appeals.example.org/start")!
        ),
        caseNumber: number
    )

    /// The rumor the operator writes for `update`.
    static func rumor(_ update: ReportTicket.Update, text: String = "We removed the listing.") -> UnsignedEvent {
        coding.rumor(for: update, from: Samples.operatorKey.publicKey, to: reporter, text: text)
    }

    @Test("A decided update reads back as itself, from a chat message to the reporter")
    func aDecisionRoundTrips() {
        let update = ReportTicket.Update(
            number: Self.number,
            state: .decided,
            date: Samples.now,
            dueDate: Samples.now.addingTimeInterval(86_400),
            decision: Self.decision,
            recordDigest: Self.digest
        )

        let rumor = Self.rumor(update)

        #expect(rumor.kind == .directMessage)
        #expect(rumor.author == Samples.operatorKey.publicKey)
        #expect(rumor.content == "We removed the listing.")
        #expect(rumor.createdAt == Samples.now)
        #expect(rumor.tags.first == .publicKey(Self.reporter))
        #expect(Self.coding.update(from: rumor, author: Samples.operatorKey.publicKey) == update)
    }

    @Test("Each tag is written as the operator's notices write it")
    func theTags() {
        let update = ReportTicket.Update(
            number: Self.number,
            state: .decided,
            date: Samples.now,
            dueDate: Date(timeIntervalSince1970: 1_800_086_400),
            decision: Self.decision,
            recordDigest: Self.digest
        )

        #expect(Self.rumor(update).tags.map(\.fields) == [
            ["p", Self.reporter.hexEncodedString()],
            ["ticket", Self.number.rawValue],
            ["state", "decided"],
            ["due", "1800086400"],
            ["digest", Self.digest],
            ["outcome", "removed"],
            ["decided", "1799996400"],
            ["automated", "true"],
            ["reason", "scam", "Asked for payment outside the app"],
            ["reason", "repeat", "Posted again", "The third time this month"],
            ["appeal", "open"],
            ["appeal-until", "1801209600"],
            ["appeal-route", "https://appeals.example.org/start"]
        ])
    }

    @Test("An update with no decision, due date or digest carries only the ticket and its state")
    func aBareUpdateRoundTrips() {
        let update = ReportTicket.Update(number: Self.number, state: .acknowledged, date: Samples.now)

        let rumor = Self.rumor(update)

        #expect(rumor.tags.map(\.name) == ["p", "ticket", "state"])
        #expect(Self.coding.update(from: rumor, author: Samples.operatorKey.publicKey) == update)
    }

    @Test("A decision without its own date or appeal state is dated as the update, and its appeal is open")
    func theNoticesShortestDecision() throws {
        let rumor = UnsignedEvent(
            author: Samples.operatorKey.publicKey,
            kind: .directMessage,
            tags: [
                .publicKey(Self.reporter),
                Event.Tag("ticket", [Self.number.rawValue]),
                Event.Tag("state", ["decided"]),
                Event.Tag("outcome", ["dismissed"]),
                Event.Tag("appeal-until", ["1801209600"])
            ],
            content: "We found nothing to act on.",
            createdAt: Samples.now
        )

        let update = try #require(Self.coding.update(from: rumor, author: Samples.operatorKey.publicKey))

        #expect(update.decision == ModerationDecision(
            outcome: .dismissed,
            decisionDate: Samples.now,
            appeal: ModerationDecision.Appeal(deadlineDate: Date(timeIntervalSince1970: 1_801_209_600), state: .open),
            caseNumber: Self.number
        ))
    }

    @Test("Tags it doesn't know are skipped")
    func unknownTagsAreSkipped() throws {
        var rumor = Self.rumor(ReportTicket.Update(number: Self.number, state: .acknowledged, date: Samples.now))
        rumor.tags.insert(Event.Tag("subject", ["Your report"]), at: 1)
        rumor.tags.append(Event.Tag("language", ["en"]))
        rumor.tags.append(Event.Tag("e", [String(repeating: "ab", count: 32)]))

        let update = try #require(Self.coding.update(from: rumor, author: Samples.operatorKey.publicKey))

        #expect(update == ReportTicket.Update(number: Self.number, state: .acknowledged, date: Samples.now))
    }

    @Test("A message from a key that isn't the operator's is no update, whatever it carries")
    func aNonOperatorIsIgnored() {
        let update = ReportTicket.Update(number: Self.number, state: .decided, date: Samples.now)
        let forged = Self.coding.rumor(for: update, from: Samples.stranger.publicKey, to: Self.reporter, text: "")

        #expect(Self.coding.update(from: forged, author: Samples.stranger.publicKey) == nil)
        #expect(Self.coding.update(from: Self.rumor(update), author: Samples.stranger.publicKey) == nil)
    }

    @Test("A message that isn't an update is no update")
    func otherMessagesAreNoUpdates() {
        let operatorKey = Samples.operatorKey.publicKey
        let update = Self.rumor(ReportTicket.Update(number: Self.number, state: .sent, date: Samples.now))
        let chat = UnsignedEvent.directMessage(
            "Hello", from: operatorKey, to: [Self.reporter], createdAt: Samples.now
        )
        var anotherKind = update
        anotherKind.kind = .textNote

        #expect(Self.coding.update(from: chat, author: operatorKey) == nil)
        #expect(Self.coding.update(from: anotherKind, author: operatorKey) == nil)
    }

    @Test(
        "A tag it knows that doesn't read makes the message no update",
        arguments: [
            ["ticket", "R-not-a-number"],
            ["state", "lost"],
            ["due", "-5"],
            ["due", "tomorrow"],
            ["digest", String(repeating: "5E", count: 32)],
            ["outcome", "banned"],
            ["decided", "1.5"],
            ["automated", "yes"],
            ["reason", "scam"],
            ["appeal", "maybe"],
            ["appeal-until", ""],
            ["appeal-route", "not a link"]
        ]
    )
    func aMalformedTagRefuses(_ fields: [String]) throws {
        var rumor = Self.rumor(ReportTicket.Update(
            number: Self.number, state: .decided, date: Samples.now, decision: Self.decision
        ))
        let tag = try Event.Tag(fields: fields)
        rumor.tags.removeAll { $0.name == tag.name }
        rumor.tags.append(tag)

        #expect(Self.coding.update(from: rumor, author: Samples.operatorKey.publicKey) == nil)
    }

    @Test("A message with no ticket or no state, or a decision's tags without its outcome, is no update")
    func aMissingPartRefuses() {
        let full = Self.rumor(ReportTicket.Update(
            number: Self.number, state: .decided, date: Samples.now, decision: Self.decision
        ))
        let operatorKey = Samples.operatorKey.publicKey

        for name in ["ticket", "state", "outcome"] {
            var rumor = full
            rumor.tags.removeAll { $0.name == name }
            #expect(Self.coding.update(from: rumor, author: operatorKey) == nil, "without \(name)")
        }
    }

    @Test("A message whose author isn't the one who sealed it is no update")
    func theSealersKeyMustBeTheAuthors() {
        let update = Self.rumor(ReportTicket.Update(number: Self.number, state: .sent, date: Samples.now))
        let other = PrivateKey(testSeed: "second-operator").publicKey
        let coding = TicketUpdateCoding(operators: [Samples.operatorKey.publicKey, other])

        #expect(coding.update(from: update, author: other) == nil)
    }
}
