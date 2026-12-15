import NamusKitTesting
import Synchronization

/// A ``ManualClock`` that runs a step a test arms, once, as the next sleep on it is cancelled, before the cancel
/// returns.
///
/// The renderer times work outside the app with a sleep it cancels the moment the work ends in time, before the code
/// that awaited the work goes on. A step that moves the clock then puts time between the two, deterministically: as
/// when a service answers just before a run's time ends and the main actor takes the answer just after.
final class CancelHookClock: Clock, Sendable {
    typealias Instant = TestInstant

    /// The clock the test moves and waits on.
    let base: ManualClock
    private let step = Mutex<(@Sendable () -> Void)?>(nil)

    init(base: ManualClock = ManualClock()) {
        self.base = base
    }

    var now: TestInstant { base.now }
    var minimumResolution: Duration { base.minimumResolution }

    /// Runs `step` once, as the next sleep on the clock is cancelled.
    func onNextCancelledSleep(_ step: @escaping @Sendable () -> Void) {
        self.step.withLock { $0 = step }
    }

    func sleep(until deadline: TestInstant, tolerance: Duration? = nil) async throws {
        try await withTaskCancellationHandler {
            try await base.sleep(until: deadline, tolerance: tolerance)
        } onCancel: {
            let armed = step.withLock { step in
                defer { step = nil }
                return step
            }
            armed?()
        }
    }
}
