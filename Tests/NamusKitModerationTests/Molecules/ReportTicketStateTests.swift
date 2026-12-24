import Foundation
import NamusKitModeration
import Testing

/// The one map of a ticket's states, which the device and the operator both keep: the moves it allows, and a ticket
/// moved by the operator's updates through it.
struct ReportTicketStateTests {
    typealias State = ReportTicket.State

    /// The moves the map allows, as the design lists them: waiting to sent to acknowledged to decided; decided to
    /// appealed and back; decided to closed; and a refusal or a duplicate to failed, while the report is waiting to be
    /// sent or has just been sent. Every other pair of states is refused.
    static let allowed: Set<Move> = [
        Move(.waiting, .sent), Move(.sent, .acknowledged), Move(.acknowledged, .decided),
        Move(.decided, .appealed), Move(.appealed, .decided), Move(.decided, .closed),
        Move(.waiting, .failed), Move(.sent, .failed)
    ]

    /// Every pair of states, the same state twice among them.
    static let everyPair: [Move] = State.allCases.flatMap { from in State.allCases.map { Move(from, $0) } }

    struct Move: Hashable, Sendable, CustomTestStringConvertible {
        let from: State
        let next: State

        init(_ from: State, _ next: State) {
            self.from = from
            self.next = next
        }

        var testDescription: String { "\(from.rawValue) to \(next.rawValue)" }
    }

    // MARK: The map

    @Test("Each pair of states is allowed only when the map lists it", arguments: everyPair)
    func eachPair(_ move: Move) {
        #expect(move.from.canMove(to: move.next) == Self.allowed.contains(move))
    }

    @Test("The map covers all 49 pairs, and allows 8 of them")
    func pairCount() {
        #expect(Self.everyPair.count == 49)
        #expect(Self.everyPair.filter { $0.from.canMove(to: $0.next) }.count == 8)
    }

    @Test("Closed and failed are the end: nothing moves on from them")
    func endStates() {
        for next in State.allCases {
            #expect(State.closed.canMove(to: next) == false)
            #expect(State.failed.canMove(to: next) == false)
        }
    }

    // MARK: Applying an update

    @Test("An update along an allowed move gives the ticket in its new state, with the same number")
    func allowedUpdate() throws {
        let ticket = try Self.ticket(in: .waiting)
        let moved = try #require(ticket.applying(Self.update(ticket, to: .sent)))
        #expect(moved.state == .sent)
        #expect(moved.number == ticket.number)
        #expect(moved.id == ticket.id)
    }

    @Test("An update along a refused move gives nothing", arguments: everyPair.filter { allowed.contains($0) == false })
    func refusedUpdate(_ move: Move) throws {
        let ticket = try Self.ticket(in: move.from)
        #expect(ticket.applying(Self.update(ticket, to: move.next)) == nil)
    }

    @Test("An update for another ticket's number gives nothing, even along an allowed move")
    func anotherNumber() throws {
        let ticket = try Self.ticket(in: .waiting)
        let other = try #require(Report.ID(rawValue: "report-2"))
        let update = ReportTicket.Update(number: ReportTicket.Number(other), state: .sent, date: Self.date(60))
        #expect(ticket.applying(update) == nil)
    }

    @Test("Acknowledging records when, and the date the operator promises to decide by")
    func acknowledgement() throws {
        let ticket = try Self.ticket(in: .sent)
        let update = ReportTicket.Update(
            number: ticket.number,
            state: .acknowledged,
            date: Self.date(60),
            dueDate: Self.date(86_400)
        )
        let moved = try #require(ticket.applying(update))
        #expect(moved.acknowledgedDate == Self.date(60))
        #expect(moved.dueDate == Self.date(86_400))
    }

    @Test("A decision is kept through an appeal, and a new one replaces it")
    func decisionThroughAnAppeal() throws {
        let first = ModerationDecision(outcome: .removed, decisionDate: Self.date(3_600))
        let second = ModerationDecision(outcome: .reinstated, decisionDate: Self.date(7_200))
        let acknowledged = try Self.ticket(in: .acknowledged)
        let decided = try #require(acknowledged.applying(Self.update(acknowledged, to: .decided, decision: first)))
        #expect(decided.decision == first)
        let appealed = try #require(decided.applying(Self.update(decided, to: .appealed)))
        #expect(appealed.decision == first)
        let decidedAgain = try #require(appealed.applying(Self.update(appealed, to: .decided, decision: second)))
        #expect(decidedAgain.decision == second)
        #expect(decidedAgain.state == .decided)
    }

    @Test("An update that leaves a date or the decision out keeps the ticket's own")
    func keepsWhatTheUpdateLeavesOut() throws {
        var ticket = try Self.ticket(in: .decided)
        ticket.acknowledgedDate = Self.date(60)
        ticket.dueDate = Self.date(86_400)
        ticket.decision = ModerationDecision(outcome: .dismissed, decisionDate: Self.date(3_600))
        let closed = try #require(ticket.applying(Self.update(ticket, to: .closed)))
        #expect(closed.acknowledgedDate == ticket.acknowledgedDate)
        #expect(closed.dueDate == ticket.dueDate)
        #expect(closed.decision == ticket.decision)
        #expect(closed.state == .closed)
    }

    // MARK: Fixtures

    static func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + seconds)
    }

    static func ticket(in state: State) throws -> ReportTicket {
        ReportTicket(
            id: try #require(Report.ID(rawValue: "report-1")),
            subject: .item(try #require(ContentID(rawValue: "item-1")), owner: nil),
            reasonID: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            state: state,
            filedDate: date(0)
        )
    }

    static func update(
        _ ticket: ReportTicket,
        to state: State,
        decision: ModerationDecision? = nil
    ) -> ReportTicket.Update {
        ReportTicket.Update(number: ticket.number, state: state, date: date(120), decision: decision)
    }
}
