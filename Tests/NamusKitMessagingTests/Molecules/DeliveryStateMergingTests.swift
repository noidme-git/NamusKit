import NamusKitSync
import Testing
@testable import NamusKitMessaging

struct DeliveryStateMergingTests {
    @Test(arguments: [
        // Before any receipt, an update carries the state now, a failure and a fresh start included.
        (DeliveryState.queued, DeliveryState.sending, DeliveryState.sending),
        (.sending, .accepted, .accepted),
        (.accepted, .sending, .sending),
        (.accepted, .failed(.expired), .failed(.expired)),
        (.failed(.refused), .queued, .queued),
        (.failed(.refused), .delivered, .delivered),
        // Receipts only move forward.
        (.accepted, .delivered, .delivered),
        (.delivered, .read, .read),
        (.read, .delivered, .read),
        (.delivered, .delivered, .delivered),
        (.delivered, .accepted, .delivered),
        (.read, .sending, .read),
        (.delivered, .failed(.expired), .delivered),
        (.read, .queued, .read)
    ])
    func mergingKeepsReceiptsAndFollowsUpdates(current: DeliveryState, newer: DeliveryState, merged: DeliveryState) {
        #expect(current.merging(newer) == merged)
    }

    @Test func theOverallStateIsTheFirstFailureOrElseTheLeastAdvanced() {
        #expect(DeliveryState.overall(of: []) == nil)
        #expect(DeliveryState.overall(of: [.read]) == .read)
        #expect(DeliveryState.overall(of: [.read, .accepted, .delivered]) == .accepted)
        #expect(DeliveryState.overall(of: [.read, .failed(.evicted), .queued]) == .failed(.evicted))
    }

    @Test func everyStateHasAStorageCodeThatReadsBack() {
        let states: [DeliveryState] = [
            .queued, .sending, .accepted, .failed(.expired), .failed(.refused), .failed(.evicted), .delivered, .read
        ]
        #expect(Set(states.map(\.storageCode)).count == states.count)
        for state in states {
            #expect(DeliveryState(storageCode: state.storageCode) == state)
        }
        #expect(DeliveryState(storageCode: 99) == nil)
    }
}
