import Foundation
import Synchronization

/// Runs work that recurses deeply on a thread of its own, with a large stack.
///
/// The parser's depth is bounded by the 64 brackets a file may have open (4.13), but without optimisation one
/// level of nesting takes about 14 KiB of stack, so 64 levels don't fit in the 512 KiB of a secondary thread, the
/// kind a test or a task runs on. Work that may go that deep runs here, on a thread with ``size`` bytes of stack,
/// and the caller waits for it: a short, bounded wait that a file with shallow nesting never needs. The checker
/// runs its walk of a project's trees here too, for the same reason.
package enum LargeStack {
    /// The stack the thread gets: room for the deepest file many times over.
    package static let size = 16 << 20

    /// The result of `work`, run on a thread with a stack of ``size`` bytes. The calling thread waits for it.
    package static func run<Result: Sendable>(_ work: @escaping @Sendable () -> Result) -> Result {
        let outcome = Outcome<Result>()
        let finished = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = work()
            outcome.value.withLock { $0 = result }
            finished.signal()
        }
        thread.stackSize = size
        thread.start()
        finished.wait()
        guard let result = outcome.value.withLock({ $0 }) else {
            preconditionFailure("The thread sets its result before it signals.")
        }
        return result
    }
}

/// Where the thread leaves its result for the caller.
private final class Outcome<Result: Sendable>: Sendable {
    /// The result, once the thread has it.
    let value = Mutex<Result?>(nil)
}
