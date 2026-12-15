import NamusKitCore
import NamusKitLanguage

// How the runner waits for what an action started. Every wait for work an action started goes through
// `wait(_:from:onLateEnd:_:)`, or `bound(of:from:)` and then `wait(within:onLateEnd:_:)`, so each has a bound: work
// outside the app its time limit on the app's clock and the time its run has left, the person's own answer the life of
// its list, and a wait no one could answer never starts. The one wait that doesn't go through them is a link's
// question, which its screen holds and answers no as it leaves, asked only when a person can answer it
// (`Origin.canAskThePerson`); the time it takes isn't counted against its run either.
extension ActionRunner {
    /// What an action waits for, which decides what else ends the wait.
    enum Wait: Equatable {
        /// Work outside the app: a capability's call, a backend's answer, a source's reload, the system's status of a
        /// permission, or the app's routes opening a link. It's given up on as failed once `limit` passes on the app's
        /// clock, so work that never returns can't keep its node's next tap waiting, and it ends by the time its run
        /// has left at the latest.
        case outside(within: Duration)
        /// The person's own answer: to a permission's prompt, to the share sheet, to the system opening a link
        /// outside the app, which may ask them again, and to a capability that waits on them and states no timeout,
        /// such as a purchase whose system sheet they're reading. No time limit cuts it, so a person is never hurried,
        /// and the time it takes isn't counted against its run. It starts only when a person can answer it: never in
        /// a list that runs as its screen leaves, or one already cancelled. It ends when they answer, or at once when
        /// its list is cancelled, as when its screen leaves, even when what shows the question ignores the
        /// cancellation, as the system's prompts do.
        case onThePerson
    }

    /// A wait that may start now, as ``bound(of:from:)`` found it: the clock it's timed on, the run it belongs to, and
    /// what holds work outside the app. Only `bound(of:from:)` makes one, and a wait given one always starts its work,
    /// so a caller may take what only the work's end frees, such as an exclusive capability's slot, once it has one.
    struct Bound {
        fileprivate let stopwatch: Stopwatch
        fileprivate let budget: RunBudget
        /// What holds work outside the app: its own time limit or the time the run has left; nil for the person's own
        /// answer, which no time limit cuts.
        fileprivate let hold: RunBudget.Hold?
    }

    /// The bound of `wait` for the run `origin` belongs to; nil when the wait mustn't start: work outside the app the
    /// run has no time left for, a wait on the person no one could answer, as in a list that runs as its screen
    /// leaves or one already cancelled, or a run whose app has gone. Nothing is started then, so nothing need be
    /// undone.
    func bound(of wait: Wait, from origin: Origin) -> Bound? {
        guard let stopwatch = runtime?.configuration.stopwatch else { return nil }
        switch wait {
        case .outside(let limit):
            guard let hold = origin.budget.hold(limit) else { return nil }
            return Bound(stopwatch: stopwatch, budget: origin.budget, hold: hold)
        case .onThePerson:
            guard origin.canAskThePerson else { return nil }
            return Bound(stopwatch: stopwatch, budget: origin.budget, hold: nil)
        }
    }

    /// What `work` returns, waiting for it as `bound` holds it on the app's clock. The work always starts: it runs in a
    /// task of its own, cancelled once the runner stops waiting, and how it ends after that goes to `onLateEnd`, with
    /// why the runner stopped.
    ///
    /// Work outside the app is held to its limit or the time the run has left, whichever is sooner. When the run's
    /// time is what ends the wait, the runner stops waiting as for a cancelled list, since the run ends there and its
    /// end is what's logged. The person's own answer is waited for however long it takes, and that time isn't counted
    /// against the run.
    ///
    /// - Throws: ``StoppedWaiting/timedOut`` once an outside wait's own limit passes, ``StoppedWaiting/cancelled`` once
    ///   the list is cancelled first or the run's time is spent, and otherwise what `work` throws.
    func wait<Output: Sendable>(
        within bound: Bound,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>, Deadline.Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard let hold = bound.hold else {
            return try await bound.budget.onThePerson {
                try await Deadline.run(
                    within: nil,
                    on: bound.stopwatch,
                    orThrow: StoppedWaiting.init,
                    onLateEnd: onLateEnd,
                    work
                )
            }
        }
        let isTheRuns = hold.isTheRuns
        let ending: @Sendable (Deadline.Ending) -> Deadline.Ending = { isTheRuns ? .cancelled : $0 }
        return try await Deadline.run(
            within: hold.limit,
            on: bound.stopwatch,
            orThrow: { StoppedWaiting(ending($0)) },
            onLateEnd: { onLateEnd($0, ending($1)) },
            work
        )
    }

    /// What `work` returns, waiting for it as `wait` says for the run `origin` belongs to: its ``bound(of:from:)``,
    /// then ``wait(within:onLateEnd:_:)``. For a caller that holds nothing only the work's end frees.
    ///
    /// - Throws: ``StoppedWaiting/cancelled`` when the wait mustn't start, and otherwise what
    ///   ``wait(within:onLateEnd:_:)`` throws.
    func wait<Output: Sendable>(
        _ wait: Wait,
        from origin: Origin,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>, Deadline.Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard let bound = bound(of: wait, from: origin) else { throw StoppedWaiting.cancelled }
        return try await self.wait(within: bound, onLateEnd: onLateEnd, work)
    }

    /// Ends the call of `name` as cancelled because its screen has gone, or its list was cancelled with it, and writes
    /// so at info: no one is left to answer it.
    func cancelledWithItsScreen(_ name: QualifiedName) -> Outcome {
        log.info("\(public: name) was cancelled: its screen has gone")
        return .failed(.cancelled)
    }
}
