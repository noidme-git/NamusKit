/// Lets other tasks run for the settle window, without sleeping, so a test can then check that something didn't happen:
///
/// ```swift
/// history.stop()
/// center.reportEnded(call.id, reason: .remoteHungUp)
/// await settle()
/// #expect(history.records.isEmpty)
/// ```
///
/// The settle window is 10,000 turns. On the caller's actor, such as the main actor, every task queued there takes a
/// step before each turn ends, so work the test started there has had 10,000 steps by the end; work elsewhere runs
/// alongside meanwhile. On a Mac at rest it lasts about 70 ms on the main actor and 5 ms off it. It's the one window
/// the package's tests wait out, so a check that something didn't happen means the same in every kit.
///
/// No window can prove that something will never happen, only that it didn't within the window. So wait for a sign
/// that the work has finished where there is one, such as the ``ManualClock``'s next sleep or a count a fake keeps
/// with its own wait, and keep the window for work that leaves none. A fact that must come true waits with
/// ``eventually(isolation:_:)`` instead, which ends as soon as it holds.
///
/// A suite's time limit, such as `.timeLimit(.minutes(1))`, cancels the test: the window then ends at once.
///
/// - Parameter isolation: Where the window runs: the caller's actor, by default, so it's the caller's queue that
///   other work takes its steps in.
public func settle(isolation: isolated (any Actor)? = #isolation) async {
    for _ in 0..<10_000 where !Task.isCancelled {
        await Task.yield()
    }
}
