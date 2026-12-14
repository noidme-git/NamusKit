import NamusKitCore
import NamusKitLanguage

// How the runner waits for what an action started. Every wait for work an action started goes through
// `wait(_:from:onLateEnd:_:)`, so each has a bound: work outside the app its time limit on the app's clock and the time
// its run has left, the person's own answer the life of its list. The one wait that doesn't is a link's question,
// which its screen holds and answers no as it leaves; the time it takes isn't counted against its run either.
extension ActionRunner {
    /// What an action waits for, which decides what else ends the wait.
    enum Wait {
        /// Work outside the app: a capability's call, a backend's answer, a source's reload, the system's status of a
        /// permission, or the app's routes opening a link. It's given up on as failed once `limit` passes on the app's
        /// clock, so work that never returns can't keep its node's next tap waiting, and it ends by the time its run
        /// has left at the latest.
        case outside(within: Duration)
        /// The person's own answer: to a permission's prompt, to the share sheet, to the system opening a link
        /// outside the app, which may ask them again, and to a capability that waits on them and states no timeout,
        /// such as a purchase whose system sheet they're reading. No time limit cuts it, so a person is never hurried,
        /// and the time it takes isn't counted against its run. It ends when they answer, or at once when its list is
        /// cancelled, as when its screen leaves, even when what shows the question ignores the cancellation, as the
        /// system's prompts do.
        case onThePerson
    }

    /// What `work` returns, waiting for it as `wait` says on the app's clock, for the run `origin` belongs to. The
    /// work runs in a task of its own, cancelled once the runner stops waiting, and how it ends after that goes to
    /// `onLateEnd`, with why the runner stopped.
    ///
    /// Work outside the app is held to its limit or the time the run has left, whichever is sooner. When the run's
    /// time is what ends the wait, the runner stops waiting as for a cancelled list, since the run ends there and its
    /// end is what's logged; and work the run has no time left for doesn't start.
    ///
    /// - Throws: ``StoppedWaiting/timedOut`` once an outside wait's own limit passes, ``StoppedWaiting/cancelled`` once
    ///   the list is cancelled first, the run's time is spent or the run has gone, and otherwise what `work` throws.
    func wait<Output: Sendable>(
        _ wait: Wait,
        from origin: Origin,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>, Deadline.Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard let stopwatch = runtime?.configuration.stopwatch else { throw StoppedWaiting.cancelled }
        let budget = origin.budget
        switch wait {
        case .outside(let limit):
            guard let hold = budget.hold(limit) else { throw StoppedWaiting.cancelled }
            let isTheRuns = hold.isTheRuns
            let ending: @Sendable (Deadline.Ending) -> Deadline.Ending = { isTheRuns ? .cancelled : $0 }
            return try await Deadline.run(
                within: hold.limit,
                on: stopwatch,
                orThrow: { StoppedWaiting(ending($0)) },
                onLateEnd: { onLateEnd($0, ending($1)) },
                work
            )
        case .onThePerson:
            return try await budget.onThePerson {
                try await Deadline.run(
                    within: nil,
                    on: stopwatch,
                    orThrow: StoppedWaiting.init,
                    onLateEnd: onLateEnd,
                    work
                )
            }
        }
    }

    /// Ends the call of `name` as cancelled because its screen has gone, or its list was cancelled with it, and writes
    /// so at info: no one is left to answer it.
    func cancelledWithItsScreen(_ name: QualifiedName) -> Outcome {
        log.info("\(public: name) was cancelled: its screen has gone")
        return .failed(.cancelled)
    }
}
