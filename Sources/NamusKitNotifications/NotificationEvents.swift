import Synchronization

/// What the person does with the app's notifications, in the order they do it, for one place in the app to handle.
///
/// Start iterating where the app starts, so a tap that launched the app is handled too: events wait until the loop
/// asks for them.
///
/// ```swift
/// Task {
///     for await event in notifier.events {
///         await handle(event)
///     }
/// }
/// ```
///
/// The system learns that the app has handled an event when the loop asks for the next one. So handle each event
/// inside the loop, awaiting the work it starts: an action taken from the lock screen runs while the app is in the
/// background, and the system may suspend the app as soon as it learns the event was handled. If the loop takes
/// longer than the notifier's time limit, the system is told anyway, and the loop still gets every event.
///
/// Iterate it from one task only: each event goes to one loop.
public struct NotificationEvents: AsyncSequence, Sendable {
    /// The events are ``NotificationEvent`` values.
    public typealias Element = NotificationEvent
    /// Iterating never fails.
    public typealias Failure = Never

    private let deliveries: AsyncStream<EventDelivery>

    init(_ deliveries: AsyncStream<EventDelivery>) {
        self.deliveries = deliveries
    }

    /// Makes the iterator a `for await` loop uses.
    public func makeAsyncIterator() -> Iterator {
        Iterator(deliveries.makeAsyncIterator())
    }

    /// Gives the events one at a time, telling the system the previous one was handled each time it's asked for the
    /// next, and when the loop ends.
    public struct Iterator: AsyncIteratorProtocol {
        /// The events are ``NotificationEvent`` values.
        public typealias Element = NotificationEvent
        /// Iterating never fails.
        public typealias Failure = Never

        private var base: AsyncStream<EventDelivery>.Iterator
        private let current = HeldDelivery()

        init(_ base: AsyncStream<EventDelivery>.Iterator) {
            self.base = base
        }

        /// The next event, once there is one, after telling the system the previous one was handled; nil once the
        /// notifier is gone.
        public mutating func next() async -> NotificationEvent? {
            current.finish()
            guard let delivery = await base.next() else { return nil }
            current.hold(delivery.handling)
            return delivery.event
        }

        /// The next event, once there is one, after telling the system the previous one was handled; nil once the
        /// notifier is gone. The loop's actor waits for it without leaving its isolation.
        public mutating func next(isolation actor: isolated (any Actor)?) async -> NotificationEvent? {
            current.finish()
            guard let delivery = await base.next(isolation: actor) else { return nil }
            current.hold(delivery.handling)
            return delivery.event
        }
    }
}

/// An event on its way to the app, with the signal that tells the system it was handled.
struct EventDelivery: Sendable {
    let event: NotificationEvent
    let handling: EventHandling
}

/// Whether the app has handled one event: finished once, by whichever comes first of the loop asking for the next
/// event, the loop ending, and the time limit.
final class EventHandling: Sendable {
    private struct State {
        var isFinished = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Marks the event handled and wakes whoever waits for it.
    ///
    /// - Returns: Whether this call finished it: false when it was finished already.
    @discardableResult
    func finish() -> Bool {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>]? in
            guard !state.isFinished else { return nil }
            state.isFinished = true
            defer { state.waiters = [] }
            return state.waiters
        }
        guard let waiters else { return false }
        for waiter in waiters {
            waiter.resume()
        }
        return true
    }

    /// Returns once the event is handled.
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isFinished = state.withLock { state in
                if !state.isFinished {
                    state.waiters.append(continuation)
                }
                return state.isFinished
            }
            if isFinished {
                continuation.resume()
            }
        }
    }
}

/// The event an iterator gave last, until it's handled. When the iterator goes, at the end of its loop, so does the
/// wait.
private final class HeldDelivery {
    private var handling: EventHandling?

    func hold(_ handling: EventHandling) {
        self.handling = handling
    }

    func finish() {
        handling?.finish()
        handling = nil
    }

    deinit {
        handling?.finish()
    }
}
