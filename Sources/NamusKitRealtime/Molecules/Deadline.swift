import NamusKitCore

/// The value `operation` gives, unless `timeout` passes on `stopwatch` first.
///
/// When the timeout wins, `onTimeout` runs, the operation is cancelled, and the call throws ``RealtimeError/timedOut``
/// at once, without waiting for the operation to end: one that ignores its cancellation finishes on its own, and a
/// value it still gives goes to `discard`, so that a socket opened too late is closed rather than leaked. The same
/// happens when the calling task is cancelled, which throws ``RealtimeError/cancelled``. The race is decided in one
/// place, so `onTimeout` never runs once the operation has won.
func withDeadline<Value: Sendable>(
    _ timeout: Duration,
    on stopwatch: Stopwatch,
    onTimeout: @escaping @Sendable () -> Void = {},
    discard: @escaping @Sendable (Value) -> Void = { _ in },
    operation: @escaping @Sendable () async throws(RealtimeError) -> Value
) async throws(RealtimeError) -> Value {
    let outcome = CompletionSlot<Value>()
    // The deadline counts from the call, however late the timer's task starts.
    let deadline = stopwatch.elapsed + timeout
    let work = Task {
        let result: Result<Value, RealtimeError>
        do throws(RealtimeError) {
            result = .success(try await operation())
        } catch {
            result = .failure(error)
        }
        if !outcome.resolve(result), case .success(let value) = result {
            discard(value)
        }
    }
    let timer = Task {
        do {
            try await stopwatch.sleep(until: deadline)
        } catch {
            return
        }
        if outcome.resolve(.failure(.timedOut)) {
            onTimeout()
            work.cancel()
        }
    }
    defer {
        timer.cancel()
    }
    do throws(RealtimeError) {
        return try await outcome.value()
    } catch {
        work.cancel()
        throw error
    }
}
