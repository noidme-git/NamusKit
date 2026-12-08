/// What a deadline's race heard: the operation's result, or the timer.
private enum DeadlineEvent<Value: Sendable>: Sendable {
    case finished(Result<Value, RealtimeError>)
    case timedOut
    case timerStopped
}

/// The value `operation` gives, unless `timeout` passes on `timeline` first.
///
/// When the timeout wins, `onTimeout` runs, the operation is cancelled, and the call throws
/// ``RealtimeError/timedOut``; a value the operation still gives after that goes to `discard`, so that a socket opened
/// too late is closed rather than leaked. The race is decided in one place, so `onTimeout` never runs once the
/// operation has won.
///
/// The operation must return promptly when cancelled: the call returns only once it has.
func withDeadline<Value: Sendable>(
    _ timeout: Duration,
    on timeline: Timeline,
    onTimeout: () -> Void = {},
    discard: (Value) -> Void = { _ in },
    operation: @escaping @Sendable () async throws(RealtimeError) -> Value
) async throws(RealtimeError) -> Value {
    let outcome = await withTaskGroup(of: DeadlineEvent<Value>.self) { group in
        group.addTask {
            do throws(RealtimeError) {
                return .finished(.success(try await operation()))
            } catch {
                return .finished(.failure(error))
            }
        }
        group.addTask {
            do {
                try await timeline.sleep(for: timeout)
            } catch {
                return .timerStopped
            }
            return .timedOut
        }
        var outcome: Result<Value, RealtimeError>?
        for await event in group {
            switch event {
            case .finished(let result):
                if outcome == nil {
                    outcome = result
                    group.cancelAll()
                } else if case .success(let value) = result {
                    discard(value)
                }
            case .timedOut:
                if outcome == nil {
                    outcome = .failure(.timedOut)
                    onTimeout()
                    group.cancelAll()
                }
            case .timerStopped:
                break
            }
        }
        return outcome ?? .failure(.cancelled)
    }
    return try outcome.get()
}
