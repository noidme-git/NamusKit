// The system hands an app objects and completion handlers that aren't marked `Sendable`, though it documents them as
// safe to use from another thread. These wrappers carry them to the task that finishes the work, and nothing else may
// use them.

/// A completion handler the system gave, carried to the task that calls it. The system lets its completion handlers
/// be called from any thread; they just aren't marked `Sendable`.
struct SystemCallback<Argument>: @unchecked Sendable {
    private let body: (Argument) -> Void

    init(_ body: @escaping (Argument) -> Void) {
        self.body = body
    }

    func call(_ argument: Argument) {
        body(argument)
    }
}

/// An immutable object the system gave, such as a notification's content, carried to the task that reads it.
struct SystemObject<Object: AnyObject>: @unchecked Sendable {
    let object: Object

    init(_ object: Object) {
        self.object = object
    }
}

/// A scheduler's delegate, held weakly, so the scheduler doesn't keep it once whoever set it is gone.
struct WeakDelegate: Sendable {
    weak var delegate: (any NotificationSchedulerDelegate)?
}
