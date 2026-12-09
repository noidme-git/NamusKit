import Foundation
import NamusKitCalls
import NamusKitUI
import Testing
@testable import NamusKitCallsUI

@Suite("Calls list entries from calls")
struct CallSummaryAdapterTests {
    /// The outcome of a call that never connected, by reason, for each direction, as `CallSummary`'s table says.
    static let unconnectedOutcomes: [ReasonRow<CallSummary.Outcome>] = [
        ReasonRow(.hungUp, .missed, .cancelled),
        ReasonRow(.declined, .declined, .declined),
        ReasonRow(.declinedElsewhere, .declined, .declined),
        ReasonRow(.remoteDeclined, .declined, .declined),
        ReasonRow(.answeredElsewhere, .answered, .answered),
        ReasonRow(.unanswered, .missed, .unanswered),
        ReasonRow(.remoteHungUp, .missed, .unanswered),
        ReasonRow(.silenced, .missed, .unanswered),
        ReasonRow(.busy, .missed, .unanswered),
        ReasonRow(.remoteBusy, .missed, .unanswered),
        ReasonRow(.couldNotConnect, .missed, .unanswered),
        ReasonRow(.connectionLost, .missed, .unanswered),
        ReasonRow(.failed, .missed, .unanswered)
    ]

    @Test("A call that never connected has the outcome CallSummary's table gives its reason and direction")
    func unconnected() {
        #expect(Set(Self.unconnectedOutcomes.map(\.reason)) == Set(CallEndReason.allCases))
        for row in Self.unconnectedOutcomes {
            #expect(
                CallSummary.Outcome(endReason: row.reason, direction: .incoming, wasConnected: false) == row.incoming,
                "\(row.reason) incoming"
            )
            #expect(
                CallSummary.Outcome(endReason: row.reason, direction: .outgoing, wasConnected: false) == row.outgoing,
                "\(row.reason) outgoing"
            )
        }
    }

    @Test("A call that was through is answered, however it ended", arguments: CallEndReason.allCases)
    func connectedIsAnswered(reason: CallEndReason) {
        #expect(CallSummary.Outcome(endReason: reason, direction: .incoming, wasConnected: true) == .answered)
        #expect(CallSummary.Outcome(endReason: reason, direction: .outgoing, wasConnected: true) == .answered)
    }

    @Test("A call's direction is the list's")
    func direction() {
        #expect(CallSummary.Direction(Call.Direction.incoming) == .incoming)
        #expect(CallSummary.Direction(Call.Direction.outgoing) == .outgoing)
    }

    @Test("A run's entry shows its newest call, counts them all, and is known by its oldest")
    func runEntry() {
        let oldest = makeRecord(.unanswered, hasVideo: true, startAt: 100)
        let newest = makeRecord(.unanswered, hasVideo: true, startAt: 300)
        let participant = ParticipantSummary(name: "Zebra Sam", colorSeed: "seed")
        let entry = CallSummary([newest, oldest], participant: participant)
        #expect(entry.id == oldest.id.uuidString)
        #expect(entry.name == "Zebra Sam")
        #expect(entry.colorSeed == "seed")
        #expect(entry.direction == .incoming)
        #expect(entry.hasVideo)
        #expect(entry.outcome == .missed)
        #expect(entry.callCount == 2)
        #expect(entry.date == at(300))
        #expect(entry.duration == nil)
    }

    @Test("An answered call's entry has its length")
    func answeredEntry() {
        let record = makeRecord(.remoteHungUp, direction: .outgoing, startAt: 0, connectedAt: 5, endedAt: 65)
        let entry = CallSummary([record], participant: ParticipantSummary(name: "Zebra Sam", colorSeed: "seed"))
        #expect(entry.outcome == .answered)
        #expect(entry.duration == .seconds(60))
        #expect(entry.callCount == 1)
        #expect(entry.id == record.id.uuidString)
    }
}
