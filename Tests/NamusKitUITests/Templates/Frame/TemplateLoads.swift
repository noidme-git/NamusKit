import Testing

/// An app's request for more, as the template tests stand in for one: it counts each time it starts, waits until the
/// test opens it, then notes whether it was cancelled while it waited, and counts each time it ends.
@MainActor
final class LoadGate {
    /// How many requests started.
    private(set) var started = 0
    /// How many requests found themselves cancelled when they went on.
    private(set) var cancelled = 0
    /// How many requests ended.
    private(set) var finished = 0

    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// A gate that's shut, so each request waits, or open, so each ends at once.
    init(isOpen: Bool = false) {
        self.isOpen = isOpen
    }

    /// The request itself: what a template runs as the app's `loadMore`.
    func load() async {
        started += 1
        if !isOpen {
            await withCheckedContinuation { continuation in
                waiting.append(continuation)
            }
        }
        if Task.isCancelled {
            cancelled += 1
        }
        finished += 1
    }

    /// Lets every request waiting go on, and every later one end at once.
    func open() {
        isOpen = true
        release()
    }

    /// Lets every request waiting go on, and keeps the gate as it is, so a later one waits again while it's shut.
    func release() {
        let resumed = waiting
        waiting = []
        for continuation in resumed {
            continuation.resume()
        }
    }
}

/// Lets the main actor run the work a drawing left queued on it, such as a template's request for more, before a test
/// looks at what it did: everything here runs on the main actor, so a bounded number of turns runs it all, with no
/// clock and no sleep.
@MainActor
func settle() async {
    for _ in 0..<20 {
        await Task.yield()
    }
}
