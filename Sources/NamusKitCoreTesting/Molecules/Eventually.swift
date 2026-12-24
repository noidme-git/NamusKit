/// Waits until `condition` holds, without sleeping: other tasks run between checks. Returns true once it holds.
///
/// Use it for a fact the work under test sets on its own time, such as a fake's record or a model's state:
///
/// ```swift
/// #expect(await eventually { sender.delivered.count == 2 })
/// ```
///
/// No count of turns bounds the wait, so a busy machine can't end it early. A condition that never holds is ended by
/// the suite's time limit, such as `.timeLimit(.minutes(1))`, which cancels the test: the wait then returns the
/// condition as it is, false, and the test's expectation fails instead of the run hanging. Give every suite that waits
/// a time limit.
///
/// It can't tell that something didn't happen: wait instead for a sign that the work has finished, such as the
/// ``ManualClock``'s next sleep or a count a fake keeps with its own wait, or for work that leaves none, the settle
/// window, ``settle(isolation:)``, and check after it.
///
/// - Parameters:
///   - isolation: Where the condition runs: the caller's actor, by default, so it can read the caller's state.
///   - condition: The fact waited for. It's checked once at the start and again after each turn other tasks get.
/// - Returns: True once the condition holds; false when the waiting task is cancelled while it doesn't.
public func eventually(
    isolation: isolated (any Actor)? = #isolation,
    _ condition: () async -> Bool
) async -> Bool {
    while !Task.isCancelled {
        if await condition() {
            return true
        }
        await Task.yield()
    }
    return await condition()
}
