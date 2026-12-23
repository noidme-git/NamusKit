import Foundation
import NamusKitListings
import Testing

/// When an owner may appeal a decision.
struct ModerationDecisionTests {
    typealias Appeal = ModerationDecision.Appeal

    @Test("An open appeal may be made until its time ends, and one with no end at any time")
    func openUntilItsEnd() {
        #expect(Appeal(endDate: Samples.hour(1), state: .open).isOpen(at: Samples.now))
        #expect(Appeal(endDate: Samples.now, state: .open).isOpen(at: Samples.now) == false)
        #expect(Appeal(endDate: Samples.day(-1), state: .open).isOpen(at: Samples.now) == false)
        #expect(Appeal(state: .open).isOpen(at: Samples.day(400)))
    }

    @Test(
        "An appeal already made or decided can't be made again",
        arguments: [Appeal.State.pending, .upheld, .overturned]
    )
    func closedStates(state: Appeal.State) {
        #expect(Appeal(endDate: Samples.day(5), state: state).isOpen(at: Samples.now) == false)
    }
}
