import NamusKitCore

/// Work held to a time limit on the app's clock, for work outside the app, such as a capability or a source's reload,
/// that may never return.
///
/// The caller gets the work's result when it ends within the limit, and ``Passed`` once the limit has passed; either
/// way the other side is cancelled. The work runs in a task of its own, so a call that ignores cancellation can't keep
/// its caller waiting: it's left to end on its own, and what it returns then is dropped. Cancelling the caller ends
/// the wait at once with `CancellationError`, and cancels the work.
///
/// It's pure scheduling: what calls it logs what it decides.
enum Deadline {
    /// The limit passed before the work ended.
    struct Passed: Error, Equatable {}

    /// The result of `work`, unless `limit` passes first on `stopwatch`.
    ///
    /// - Throws: ``Passed`` once the limit has passed, `CancellationError` when the caller is cancelled, and otherwise
    ///   what `work` throws.
    static func run<Output: Sendable>(
        within limit: Duration,
        on stopwatch: Stopwatch,
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let deadline = stopwatch.elapsed + limit
        let (outcomes, sender) = AsyncStream.makeStream(
            of: Result<Output, any Error>.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        let worker = Task {
            do {
                sender.yield(.success(try await work()))
            } catch {
                sender.yield(.failure(error))
            }
        }
        let timer = Task {
            guard (try? await stopwatch.sleep(until: deadline)) != nil else { return }
            sender.yield(.failure(Passed()))
        }
        defer {
            worker.cancel()
            timer.cancel()
            sender.finish()
        }
        var iterator = outcomes.makeAsyncIterator()
        guard let first = await iterator.next() else { throw CancellationError() }
        return try first.get()
    }
}
