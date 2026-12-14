import NamusKitCore
import NamusKitLanguage

// How the runner waits for what an action started. Every wait an action makes goes through `wait(_:onLateEnd:_:)`, so
// each has a bound: work outside the app its time limit on the app's clock, the person's own answer the life of its
// list.
extension ActionRunner {
    /// What an action waits for, which decides what else ends the wait.
    enum Wait {
        /// Work outside the app: a capability's call, a backend's answer, a source's reload, the system's status of a
        /// permission, or the app's routes opening a link. It's given up on as failed once `limit` passes on the app's
        /// clock, so work that never returns can't keep its node's next tap waiting.
        case outside(within: Duration)
        /// The person's own answer: to a permission's prompt, to the share sheet, to the system opening a link
        /// outside the app, which may ask them again, and to a capability that waits on them and states no timeout,
        /// such as a purchase whose system sheet they're reading. No time limit cuts it, so a person is never hurried.
        /// It ends when they answer, or at once when its list is cancelled, as when its screen leaves, even when what
        /// shows the question ignores the cancellation, as the system's prompts do.
        case onThePerson
    }

    /// What `work` returns, waiting for it as `wait` says on the app's clock. The work runs in a task of its own,
    /// cancelled once the runner stops waiting, and how it ends after that goes to `onLateEnd`, with why the runner
    /// stopped.
    ///
    /// - Throws: ``StoppedWaiting/timedOut`` once an outside wait's limit passes, ``StoppedWaiting/cancelled`` once the
    ///   list is cancelled first or the run has gone, and otherwise what `work` throws.
    func wait<Output: Sendable>(
        _ wait: Wait,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>, Deadline.Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard let stopwatch = runtime?.configuration.stopwatch else { throw StoppedWaiting.cancelled }
        let limit: Duration? = switch wait {
        case .outside(let limit): limit
        case .onThePerson: nil
        }
        return try await Deadline.run(
            within: limit,
            on: stopwatch,
            orThrow: StoppedWaiting.init,
            onLateEnd: onLateEnd,
            work
        )
    }

    /// Ends the call of `name` as cancelled because its screen has gone, or its list was cancelled with it, and writes
    /// so at info: no one is left to answer it.
    func cancelledWithItsScreen(_ name: QualifiedName) -> Outcome {
        log.info("\(public: name) was cancelled: its screen has gone")
        return .failed(.cancelled)
    }
}
