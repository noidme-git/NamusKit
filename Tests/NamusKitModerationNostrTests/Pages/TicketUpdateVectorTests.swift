import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `ticket-updates` area: the operator's word on a ticket as its notices write it, a private chat
/// message (NIP-17, kind 14) from the operator's key to the person who reported, and the tags the kit reads back as
/// the update. Each tag has a case, as do each state and each outcome.
///
/// A case's input is the update in plain fields, as the operator's notices hold it; what it expects is the message the
/// kit writes, which reads back as the same update.
struct TicketUpdateVectorTests {
    /// An update, and the words the person reads with it.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let update: ReportTicket.Update
        let text: String

        var testDescription: String { name }
    }

    static let coding = TicketUpdateCoding(operators: [Samples.operatorKey.publicKey])
    static let author = Samples.operatorKey.publicKey
    static let recipient = PrivateKey(testSeed: "reporter").publicKey
    static let number = ReportTicket.Number(.sample("report-1"))
    static let date = Samples.now

    static let samples = tags + states + outcomes

    /// Each tag, with as little else as it needs.
    static let tags = [
        Sample("only-the-ticket-and-its-state", state: .acknowledged),
        Sample("a-due-date", state: .acknowledged, dueDate: date.addingTimeInterval(2 * 86_400)),
        Sample("the-record-digest", state: .sent, recordDigest: String(repeating: "0f", count: 32)),
        Sample("a-decision", decision: ModerationDecision(outcome: .removed, decisionDate: date)),
        Sample(
            "a-decision-made-before-the-message",
            decision: ModerationDecision(outcome: .removed, decisionDate: date.addingTimeInterval(-3_600))
        ),
        Sample(
            "an-automated-decision",
            decision: ModerationDecision(outcome: .restricted, decisionDate: date, isAutomated: true)
        ),
        Sample("reasons-with-and-without-details", decision: ModerationDecision(
            outcome: .removed,
            reasons: [
                ModerationDecision.Reason(id: "scam", title: "Asked for payment outside the app"),
                ModerationDecision.Reason(id: "repeat", title: "Posted again", details: "The third time this month")
            ],
            decisionDate: date
        )),
        Sample("an-open-appeal-with-its-deadline-and-route", decision: ModerationDecision(
            outcome: .removed,
            decisionDate: date,
            appeal: ModerationDecision.Appeal(
                deadlineDate: date.addingTimeInterval(14 * 86_400),
                state: .open,
                outsideRoute: URL(string: "https://appeals.example.org/start")!
            )
        )),
        Sample("an-appeal-under-way", state: .appealed, decision: ModerationDecision(
            outcome: .removed, decisionDate: date.addingTimeInterval(-86_400), appeal: .init(state: .pending)
        )),
        Sample("an-appeal-upheld", state: .closed, decision: ModerationDecision(
            outcome: .removed, decisionDate: date, appeal: .init(state: .upheld)
        )),
        Sample("an-appeal-that-overturned-the-decision", state: .decided, decision: ModerationDecision(
            outcome: .reinstated, decisionDate: date, appeal: .init(state: .overturned)
        ))
    ]

    /// Each state, alone.
    static let states = ReportTicket.State.allCases.map { state in
        Sample("the-state-\(state.rawValue)", state: state)
    }

    /// Each outcome, decided.
    static let outcomes = ModerationDecision.Outcome.allCases.map { outcome in
        Sample("the-outcome-\(outcome.rawValue)", decision: ModerationDecision(outcome: outcome, decisionDate: date))
    }

    /// The message the kit writes for `sample`.
    static func rumor(_ sample: Sample) -> UnsignedEvent {
        coding.rumor(for: sample.update, from: author, to: recipient, text: sample.text)
    }

    @Test(arguments: samples)
    func eachMessageReadsBackAsItsUpdate(_ sample: Sample) {
        #expect(Self.coding.update(from: Self.rumor(sample), author: Self.author) == sample.update)
    }

    @Test func theTicketUpdatesAreaIsWhatTheKitMakes() throws {
        let cases = Self.samples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: Input(sample, author: Self.author, recipient: Self.recipient),
                expect: ["rumor": Self.rumor(sample)]
            )
        }
        try RelayVectors.check(area: "ticket-updates", cases)
    }
}

extension TicketUpdateVectorTests.Sample {
    /// An update on the sample ticket, dated now, decided unless `state` says otherwise.
    init(
        _ name: String,
        state: ReportTicket.State = .decided,
        dueDate: Date? = nil,
        recordDigest: String? = nil,
        decision: ModerationDecision? = nil
    ) {
        self.name = name
        var decision = decision
        decision?.caseNumber = TicketUpdateVectorTests.number
        update = ReportTicket.Update(
            number: TicketUpdateVectorTests.number,
            state: state,
            date: TicketUpdateVectorTests.date,
            dueDate: dueDate,
            decision: decision,
            recordDigest: recordDigest
        )
        text = decision == nil ? "Your report is \(state.rawValue)." : "We looked at your report."
    }
}

extension TicketUpdateVectorTests {
    /// A case's input: the update in plain fields, the operator's key, the reporter's, and the words they read.
    struct Input: Encodable, Sendable {
        let author: String
        let recipient: String
        let text: String
        let ticket: String
        let state: String
        let date: Int
        var due: Int?
        var digest: String?
        var decision: DecisionInput?

        init(_ sample: Sample, author: PublicKey, recipient: PublicKey) {
            self.author = author.hexEncodedString()
            self.recipient = recipient.hexEncodedString()
            text = sample.text
            ticket = sample.update.number.rawValue
            state = sample.update.state.rawValue
            date = Self.seconds(sample.update.date)
            due = sample.update.dueDate.map(Self.seconds)
            digest = sample.update.recordDigest
            decision = sample.update.decision.map(DecisionInput.init)
        }

        static func seconds(_ date: Date) -> Int {
            Int(date.timeIntervalSince1970)
        }
    }

    /// A decision in plain fields.
    struct DecisionInput: Encodable, Sendable {
        let outcome: String
        let decided: Int
        let automated: Bool
        let reasons: [ReasonInput]
        var appeal: AppealInput?

        init(_ decision: ModerationDecision) {
            outcome = decision.outcome.rawValue
            decided = Input.seconds(decision.decisionDate)
            automated = decision.isAutomated
            reasons = decision.reasons.map { ReasonInput(id: $0.id, title: $0.title, details: $0.details) }
            appeal = decision.appeal.map { appeal in
                AppealInput(
                    state: appeal.state.rawValue,
                    until: appeal.deadlineDate.map(Input.seconds),
                    route: appeal.outsideRoute?.absoluteString
                )
            }
        }
    }

    /// A reason in plain fields.
    struct ReasonInput: Encodable, Sendable {
        let id: String
        let title: String
        var details: String?
    }

    /// An appeal in plain fields.
    struct AppealInput: Encodable, Sendable {
        let state: String
        var until: Int?
        var route: String?
    }
}
