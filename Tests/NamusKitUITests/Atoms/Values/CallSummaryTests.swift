import Foundation
import Testing
@testable import NamusKitUI

struct CallSummaryTests {
    @Test("A call's outcome shows in the words that fit its direction", arguments: [
        (CallSummary.Direction.incoming, CallSummary.Outcome.unanswered, CallSummary.Outcome.missed),
        (.incoming, .cancelled, .missed),
        (.incoming, .missed, .missed),
        (.incoming, .declined, .declined),
        (.incoming, .answered, .answered),
        (.outgoing, .missed, .unanswered),
        (.outgoing, .unanswered, .unanswered),
        (.outgoing, .cancelled, .cancelled),
        (.outgoing, .declined, .declined),
        (.outgoing, .answered, .answered)
    ])
    func outcome(direction: CallSummary.Direction, given: CallSummary.Outcome, shown: CallSummary.Outcome) {
        #expect(Self.call(direction: direction, outcome: given).shownOutcome == shown)
    }

    @Test("Only an answered call shows how long it lasted")
    func duration() {
        let answered = Self.call(outcome: .answered, duration: .seconds(272))
        #expect(answered.shownDuration == .seconds(272))
        #expect(Self.call(outcome: .missed, duration: .seconds(5)).shownDuration == nil)
        #expect(Self.call(outcome: .declined, duration: .seconds(5)).shownDuration == nil)
        #expect(Self.call(outcome: .answered, duration: nil).shownDuration == nil)
    }

    @Test("A negative length shows none")
    func negativeDuration() {
        #expect(Self.call(outcome: .answered, duration: .seconds(-3)).shownDuration == nil)
        #expect(Self.call(outcome: .answered, duration: .zero).shownDuration == .zero)
    }

    @Test("An entry stands for at least one call", arguments: [(3, 3), (1, 1), (0, 1), (-4, 1)])
    func callCount(given: Int, shown: Int) {
        #expect(Self.call(outcome: .missed, callCount: given).shownCallCount == shown)
    }

    @Test("An entry is a voice call for one call, coloured by its identifier, unless the app says otherwise")
    func defaults() {
        let call = Self.call(outcome: .answered)
        #expect(!call.hasVideo)
        #expect(call.callCount == 1)
        #expect(call.colorSeed == "call")
    }

    private static func call(
        direction: CallSummary.Direction = .incoming,
        outcome: CallSummary.Outcome,
        callCount: Int = 1,
        duration: Duration? = nil
    ) -> CallSummary {
        CallSummary(
            id: "call",
            name: "A",
            direction: direction,
            outcome: outcome,
            callCount: callCount,
            date: Date(timeIntervalSince1970: 1_000),
            duration: duration
        )
    }
}
