import NamusKitCore

/// A step that runs on the main actor once a stopwatch reaches a reading, unless it's cancelled first.
///
/// Cancelling is final. A step whose wait has ended, but which hasn't run yet when it's cancelled, never runs, so a
/// service that cancels one step and sets another, both on the main actor, never sees the old one act on its new
/// state: a check-in timer re-armed by a check-in, or an SOS cancelled and started again as its countdown ends.
@MainActor
struct TimedStep {
    private let task: Task<Void, Never>

    /// Waits on `stopwatch` until it reads `reading`, then runs `step`.
    ///
    /// - Parameters:
    ///   - reading: When the step runs, as a reading of the stopwatch. One already passed runs it at the next turn.
    ///   - stopwatch: The stopwatch it waits on.
    ///   - step: What runs then.
    init(at reading: Duration, on stopwatch: Stopwatch, _ step: @escaping @MainActor () -> Void) {
        task = Task { @MainActor in
            do {
                try await stopwatch.sleep(until: reading)
            } catch {
                return
            }
            // The wait can end just before a cancel that the main actor ran first: what replaced the step decides.
            guard !Task.isCancelled else { return }
            step()
        }
    }

    /// Stops the step: it never runs.
    func cancel() {
        task.cancel()
    }
}
