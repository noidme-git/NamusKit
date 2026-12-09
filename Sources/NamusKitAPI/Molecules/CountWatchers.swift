/// Waits for a count to reach a number: the test hooks that tell a test when the code under test has started waiting,
/// such as the writes waiting for a ``WriteBudget`` or the requests waiting for a credential renewal.
///
/// The actor that owns the count adds a watcher when it's asked to wait, and calls ``resume(reaching:)`` whenever the
/// count grows.
struct CountWatchers {
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    /// Adds a watcher that ``resume(reaching:)`` resumes once the count reaches `count`.
    mutating func add(_ continuation: CheckedContinuation<Void, Never>, for count: Int) {
        watchers.append((count, continuation))
    }

    /// Resumes every watcher waiting for `count` or less.
    mutating func resume(reaching count: Int) {
        let ready = watchers.filter { $0.count <= count }
        watchers.removeAll { $0.count <= count }
        for watcher in ready {
            watcher.continuation.resume()
        }
    }
}
