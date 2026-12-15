import Foundation
import Testing
@testable import NamusKitUI

@MainActor
struct AwaitedWorkTests {
    /// Thrown by work that failed on its own, as a network would.
    struct Offline: Error {}

    @Test("Work cancelled with its task ended however it reports it; outside a cancelled task only CancellationError")
    func wasCancelled() async {
        // A URL session's task throws URLError(.cancelled) once the task awaiting it is cancelled.
        let cancelled = Task { @MainActor in
            (
                url: AwaitedWork.wasCancelled(URLError(.cancelled)),
                other: AwaitedWork.wasCancelled(Offline()),
                cancellation: AwaitedWork.wasCancelled(CancellationError())
            )
        }
        cancelled.cancel()
        let inCancelledTask = await cancelled.value
        #expect(inCancelledTask.url)
        #expect(inCancelledTask.other, "anything thrown once the task is cancelled ends the work, not a failure")
        #expect(inCancelledTask.cancellation)
        #expect(AwaitedWork.wasCancelled(CancellationError()))
        #expect(!AwaitedWork.wasCancelled(Offline()))
        #expect(!AwaitedWork.wasCancelled(URLError(.cancelled)), "a session cancelled on its own while the view waits")
    }
}
