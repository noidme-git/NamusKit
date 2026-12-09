import Testing
@testable import NamusKitUI

struct TransferStateTests {
    @Test("A transfer's progress shows inside 0 to 1, and one that isn't a number shows as unknown", arguments: [
        (0.4, 0.4),
        (0, 0),
        (1, 1),
        (-0.2, 0),
        (1.7, 1),
        (Double.infinity, 1),
        (Double.nan, nil)
    ] as [(Double, Double?)])
    func progress(given: Double, shown: Double?) {
        #expect(TransferState.transferring(progress: given).resolved == .transferring(progress: shown))
    }

    @Test("A negative size shows as unknown; a known one as it is")
    func byteCount() {
        #expect(TransferState.notStarted(byteCount: -1).resolved == .notStarted(byteCount: nil))
        #expect(TransferState.notStarted(byteCount: 0).resolved == .notStarted(byteCount: 0))
        #expect(TransferState.notStarted(byteCount: 2_048).resolved == .notStarted(byteCount: 2_048))
    }

    @Test("The other states show as they are", arguments: [
        TransferState.waiting,
        .transferring(progress: nil),
        .failed,
        .cancelled,
        .complete,
        .notStarted(byteCount: nil)
    ])
    func unchanged(state: TransferState) {
        #expect(state.resolved == state)
    }
}
