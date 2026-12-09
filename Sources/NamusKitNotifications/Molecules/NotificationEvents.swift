import Synchronization

/// What the person does with the app's notifications, in the order they do it, for one place in the app to handle.
///
/// Start iterating where the app starts, so a tap that launched the app is handled too: events wait until a loop asks
/// for them.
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
/// One loop listens at a time. Starting a loop, such as when a view's task starts again, replaces the loop before it,
/// which ends. A loop whose task is cancelled ends too. Either way no event is lost: those that arrive while no loop
/// listens wait for the next one.
public struct NotificationEvents: AsyncSequence, Sendable {
    /// The events are ``NotificationEvent`` values.
    public typealias Element = NotificationEvent
    /// Iterating never fails.
    public typealias Failure = Never

    private let channel: EventChannel

    init(_ channel: EventChannel) {
        self.channel = channel
    }

    /// Makes the iterator a `for await` loop uses, which becomes the one loop that gets events, ending the one before.
    public func makeAsyncIterator() -> Iterator {
        Iterator(channel: channel, listener: channel.register())
    }

    /// Gives the events one at a time, telling the system the previous one was handled each time it's asked for the
    /// next, and when the loop ends.
    public struct Iterator: AsyncIteratorProtocol {
        private let channel: EventChannel
        private let listener: Int
        private let current = HeldDelivery()

        init(channel: EventChannel, listener: Int) {
            self.channel = channel
            self.listener = listener
        }

        /// The next event, once there is one, after telling the system the previous one was handled; nil once the
        /// notifier is gone, another loop has replaced this one, or the loop's task is cancelled.
        public mutating func next() async -> NotificationEvent? {
            await next(isolation: nil)
        }

        /// The next event, once there is one, after telling the system the previous one was handled; nil once the
        /// notifier is gone, another loop has replaced this one, or the loop's task is cancelled. The loop's actor
        /// waits for it without leaving its isolation.
        public mutating func next(isolation actor: isolated (any Actor)?) async -> NotificationEvent? {
            current.finish()
            guard let delivery = await channel.next(for: listener, isolation: actor) else { return nil }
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

/// The events on their way from a notifier to the app's loop. They wait here until a loop asks for them, so one that
/// arrives while no loop listens, or after a loop was cancelled, goes to the next loop.
///
/// One loop listens at a time: registering a listener ends the one before it.
final class EventChannel: Sendable {
    private struct Waiter {
        let listener: Int
        let continuation: CheckedContinuation<EventDelivery?, Never>
    }

    private struct State {
        /// Events no loop has taken yet, oldest first.
        var pending: [EventDelivery] = []
        /// The number of the loop that gets events; 0 before the first.
        var listener = 0
        /// The listening loop, while it waits for an event.
        var waiter: Waiter?
        var isFinished = false
    }

    private let state = Mutex(State())

    /// Makes a new loop the one that gets events, and ends the loop before it.
    ///
    /// - Returns: The new loop's number, which it asks for events with.
    func register() -> Int {
        let (listener, replaced) = state.withLock { state in
            state.listener += 1
            defer { state.waiter = nil }
            return (state.listener, state.waiter)
        }
        replaced?.continuation.resume(returning: nil)
        return listener
    }

    /// Hands `delivery` to the loop waiting for it, or keeps it until a loop asks.
    ///
    /// - Returns: False once the channel is finished, when nothing will ever take it.
    func send(_ delivery: EventDelivery) -> Bool {
        let (isAccepted, waiter) = state.withLock { state -> (Bool, Waiter?) in
            guard !state.isFinished else { return (false, nil) }
            guard let waiter = state.waiter else {
                state.pending.append(delivery)
                return (true, nil)
            }
            state.waiter = nil
            return (true, waiter)
        }
        waiter?.continuation.resume(returning: delivery)
        return isAccepted
    }

    /// Takes no more events. A loop still gets those already waiting, then ends.
    func finish() {
        let waiter = state.withLock { state in
            state.isFinished = true
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.continuation.resume(returning: nil)
    }

    /// The next event for loop `listener`, once there is one; nil when another loop has replaced it, when its task is
    /// cancelled, or once the channel is finished and no event waits. An event is taken only when it's returned, so a
    /// loop that ends while waiting leaves the events after it for the next loop.
    func next(for listener: Int, isolation actor: isolated (any Actor)? = #isolation) async -> EventDelivery? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<EventDelivery?, Never>) in
                let taken = state.withLock { state -> EventDelivery?? in
                    guard state.listener == listener, !Task.isCancelled else { return .some(nil) }
                    if !state.pending.isEmpty {
                        return .some(state.pending.removeFirst())
                    }
                    if state.isFinished {
                        return .some(nil)
                    }
                    state.waiter = Waiter(listener: listener, continuation: continuation)
                    return .none
                }
                if case .some(let delivery) = taken {
                    continuation.resume(returning: delivery)
                }
            }
        } onCancel: {
            let waiter = state.withLock { state -> Waiter? in
                guard state.waiter?.listener == listener else { return nil }
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.continuation.resume(returning: nil)
        }
    }
}

/// Whether the app has handled one event: finished once, by whichever comes first of the loop asking for the next
/// event, the loop ending, and the time limit.
final class EventHandling: Sendable {
    private struct State {
        /// Whether a call to ``finish(onClaim:)`` has taken the finish: any later one does nothing.
        var isClaimed = false
        /// Whether the claiming call is done, so waiters return.
        var isFinished = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Marks the event handled and wakes whoever waits for it.
    ///
    /// - Parameter onClaim: Runs only when this call is the one that finishes it, before anyone waiting wakes, so what
    ///   it notes about why is written before the system hears.
    /// - Returns: Whether this call finished it: false when it was finished already.
    @discardableResult
    func finish(onClaim: () -> Void = {}) -> Bool {
        let isClaimed = state.withLock { state in
            guard !state.isClaimed else { return false }
            state.isClaimed = true
            return true
        }
        guard isClaimed else { return false }
        onClaim()
        let waiters = state.withLock { state in
            state.isFinished = true
            defer { state.waiters = [] }
            return state.waiters
        }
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
