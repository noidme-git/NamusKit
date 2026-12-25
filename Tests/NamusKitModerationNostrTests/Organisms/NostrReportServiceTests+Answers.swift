import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// What the operator's relay answers, read through NamusKitNostr's `PublishVerdict`, the one reading of an answer:
/// what each answer comes to for the report, and the report made again when the relay asks for work the service can
/// do.
extension NostrReportServiceTests {
    /// What filing a report comes to: sent, or the error the desk acts on.
    enum Came: Sendable, Equatable {
        case sent
        case failed(ModerationError)

        init(_ outcome: Result<ReportTicket.Update, ModerationError>) {
            switch outcome {
            case .success(let update): self = update.state == .sent ? .sent : .failed(.refused)
            case .failure(let error): self = .failed(error)
            }
        }
    }

    /// An answer the operator's relay may give: whether it takes the report, its message, and what that comes to.
    struct Answer: Sendable, CustomTestStringConvertible {
        let isAccepted: Bool
        let message: String
        let came: Came

        init(_ isAccepted: Bool, _ message: String, _ came: Came) {
            self.isAccepted = isAccepted
            self.message = message
            self.came = came
        }

        var testDescription: String {
            message.isEmpty ? "OK" : message
        }
    }

    /// Each answer the operator's relay may give, and what it comes to.
    static let answers: [Answer] = [
        Answer(true, "", .sent),
        Answer(true, "duplicate: already have this event", .sent),
        Answer(false, "rate-limited: slow down [rate.network retry=3]", .failed(.rateLimited(retryAfter: .seconds(3)))),
        Answer(false, "rate-limited: slow down", .failed(.rateLimited(retryAfter: nil))),
        Answer(false, "error: the database is down", .failed(.unavailable)),
        Answer(false, "pow: difficulty 8 is less than 12", .failed(.refused)),
        Answer(false, "blocked: you are banned", .failed(.refused)),
        Answer(false, "invalid: a report needs a reason [intake.reason@content]", .failed(.refused)),
        Answer(false, "restricted: reports only from the app", .failed(.refused)),
        Answer(false, "auth-required: log in first", .failed(.refused)),
        Answer(false, "rate-limited: daily reports reached [quota.reports]", .failed(.refused))
    ]

    @Test("Each answer of the operator's relay comes to what its verdict says", arguments: answers)
    func eachAnswer(_ answer: Answer) async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()

        let filing = try await harness.file(
            try ReportHarness.report(), on: sockets,
            answering: [{ ReportHarness.answer($0, isAccepted: answer.isAccepted, answer.message) }]
        )

        #expect(Came(filing.outcome) == answer.came)
        #expect(filing.events.count == 1)
    }

    /// Work the service can't finish in its time on the first try: every target gets one round, so 256 zero bits are
    /// never met and the wrap has less.
    static let shortOfTime = ProofOfWork(targetBits: 256, timeLimit: .zero, fallbackTimeLimit: .zero)

    @Test("A pow answer the service's work can meet has the report wrapped and mined again once, then sent")
    func aPowAnswerIsMinedAgain() async throws {
        let harness = ReportHarness(proofOfWork: Self.shortOfTime)
        let sockets = try await harness.open()

        let filing = try await harness.file(
            try ReportHarness.report(), on: sockets,
            answering: [
                { ReportHarness.answer($0, isAccepted: false, "pow: more work needed") }, ReportHarness.accepted
            ]
        )

        #expect(try filing.update().state == .sent)
        #expect(filing.events.count == 2)
        #expect(Set(filing.events.map(\.id)).count == 2)
        #expect(try await ReportHarness.rumor(in: filing.events[1]).kind == .report)
    }

    @Test("A pow answer to the report mined again waits, as a relay that takes no more for now does")
    func aSecondPowAnswerWaits() async throws {
        let harness = ReportHarness(proofOfWork: Self.shortOfTime)
        let sockets = try await harness.open()
        let pow: @Sendable (Event) -> RelayMessage = { ReportHarness.answer($0, isAccepted: false, "pow: more work") }

        let filing = try await harness.file(try ReportHarness.report(), on: sockets, answering: [pow, pow])

        #expect(filing.outcome == .failure(.rateLimited(retryAfter: nil)))
        #expect(filing.events.count == 2)
    }

    @Test("A private report too old for the relay is wrapped again once, with a new date")
    func aPrivateReportTooOldIsWrappedAgain() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let tooOld: @Sendable (Event) -> RelayMessage = {
            ReportHarness.answer($0, isAccepted: false, "invalid: too old [dates.past]")
        }

        let filing = try await harness.file(
            try ReportHarness.report(), on: sockets, answering: [tooOld, ReportHarness.accepted]
        )

        #expect(try filing.update().state == .sent)
        #expect(filing.events.count == 2)
    }

    @Test("A public report too old for the relays is refused: making it again would change the date it was filed")
    func aPublicReportTooOldIsRefused() async throws {
        let harness = ReportHarness(delivery: .publicly)
        let sockets = try await harness.open()
        let tooOld: @Sendable (Event) -> RelayMessage = {
            ReportHarness.answer($0, isAccepted: false, "invalid: too old [dates.past]")
        }

        let filing = try await harness.file(
            try ReportHarness.report(), on: sockets, relays: [sockets.operatorRelay, sockets.publicRelay],
            answering: [tooOld]
        )

        #expect(filing.outcome == .failure(.refused))
    }
}
