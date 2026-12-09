import Synchronization

/// A queue of elements behind one stream, that knows when its consumer has handled everything: when it has taken every
/// element and asked for the next.
///
/// A consumer that loops `for await element in stream { await handle(element) }` asks for the next element only once
/// it has handled the last, so a test that waits for ``waitUntilHandled()`` knows the code under test has finished with
/// everything reported so far, without sleeping.
final class Feed<Element: Sendable>: Sendable {
    private struct State {
        var queue: [Element] = []
        var consumer: CheckedContinuation<Element?, Never>?
        var isFinished = false
        var handledWaiters: [CheckedContinuation<Void, Never>] = []

        /// Whether the consumer has taken everything and is asking for more, or will never take anything again.
        var isHandled: Bool {
            isFinished || (queue.isEmpty && consumer != nil)
        }

        mutating func takeHandledWaiters() -> [CheckedContinuation<Void, Never>] {
            guard isHandled else { return [] }
            defer { handledWaiters = [] }
            return handledWaiters
        }
    }

    private let state = Mutex(State())
    private let onEnd: @Sendable () -> Void

    /// Creates a feed that calls `onEnd` once, when its consumer has stopped for good.
    init(onEnd: @escaping @Sendable () -> Void) {
        self.onEnd = onEnd
    }

    /// The stream the consumer iterates.
    func makeStream() -> AsyncStream<Element> {
        AsyncStream(unfolding: { [self] in await next() }, onCancel: { [self] in finish() })
    }

    /// Hands `element` to the consumer, or queues it until the consumer asks.
    func push(_ element: Element) {
        let consumer = state.withLock { state -> CheckedContinuation<Element?, Never>? in
            guard !state.isFinished else { return nil }
            guard let consumer = state.consumer else {
                state.queue.append(element)
                return nil
            }
            state.consumer = nil
            return consumer
        }
        consumer?.resume(returning: element)
    }

    /// Ends the stream once the consumer has taken what's queued.
    func finish() {
        let (consumer, waiters, isNew) = state.withLock { state in
            let isNew = !state.isFinished
            state.isFinished = true
            let consumer = state.consumer
            state.consumer = nil
            return (consumer, state.takeHandledWaiters(), isNew)
        }
        consumer?.resume(returning: nil)
        waiters.forEach { $0.resume() }
        if isNew {
            onEnd()
        }
    }

    /// Returns once the consumer has handled everything pushed so far.
    func waitUntilHandled() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isHandled = state.withLock { state in
                guard !state.isHandled else { return true }
                state.handledWaiters.append(continuation)
                return false
            }
            if isHandled {
                continuation.resume()
            }
        }
    }

    private func next() async -> Element? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Element?, Never>) in
                let (element, waiters) = state.withLock { state -> (Element??, [CheckedContinuation<Void, Never>]) in
                    if !state.queue.isEmpty {
                        return (.some(state.queue.removeFirst()), [])
                    }
                    if state.isFinished || Task.isCancelled {
                        return (.some(nil), [])
                    }
                    state.consumer = continuation
                    return (nil, state.takeHandledWaiters())
                }
                waiters.forEach { $0.resume() }
                if let element {
                    continuation.resume(returning: element)
                }
            }
        } onCancel: {
            finish()
        }
    }
}
