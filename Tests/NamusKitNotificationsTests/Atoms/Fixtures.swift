import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Synchronization
@testable import NamusKitNotifications

extension NotificationContent {
    /// A message from Sam, in a chat's thread, offering the message category's actions, and naming `person` when it
    /// names one.
    static func message(
        _ body: String = "Lunch?",
        thread: String? = "chat-7",
        person: PersonID? = nil
    ) -> NotificationContent {
        NotificationContent(
            title: "Sam",
            body: body,
            threadIdentifier: thread,
            person: person,
            categoryIdentifier: "message",
            userInfo: ["chat": "7"]
        )
    }
}

extension PersonID {
    /// Sam, as the app's identifier for them.
    static let sam = PersonID(rawValue: "person-sam")!
    /// Ada, as the app's identifier for them.
    static let ada = PersonID(rawValue: "person-ada")!
}

extension NotificationCategory {
    /// A message's category: Reply with a text field, and Mark as Read.
    static let message = NotificationCategory(
        id: "message",
        actions: [
            NotificationAction(
                id: "reply",
                title: "Reply",
                textInput: .init(buttonTitle: "Send", placeholder: "Message")
            ),
            NotificationAction(id: "mark-read", title: "Mark as Read")
        ]
    )
}

/// An error for test closures to throw.
struct TestFailure: Error, Equatable {}

/// A value one task sets and another reads.
final class Locked<Value: Sendable>: Sendable {
    private let value: Mutex<Value>

    init(_ value: Value) {
        self.value = Mutex(value)
    }

    var current: Value {
        value.withLock { $0 }
    }

    func set(_ newValue: Value) {
        value.withLock { $0 = newValue }
    }
}

/// A Boolean one task sets and another reads.
final class Flag: Sendable {
    private let value = Mutex(false)

    var isSet: Bool {
        value.withLock { $0 }
    }

    func set() {
        value.withLock { $0 = true }
    }
}

/// Handles a notifier's events as an app's loop does, keeping each one, so the in-memory scheduler's `open`,
/// `chooseAction` and `dismiss` return once the event is kept. It keeps the notifier, which a scheduler holds only
/// weakly, for as long as it records.
final class EventRecorder: Sendable {
    private let notifier: Notifier
    private let recorded = Mutex<[NotificationEvent]>([])
    private let loop = Mutex<Task<Void, Never>?>(nil)

    private init(_ notifier: Notifier) {
        self.notifier = notifier
    }

    /// Starts handling `notifier`'s events, as the one loop that gets them.
    static func recording(_ notifier: Notifier) -> EventRecorder {
        let recorder = EventRecorder(notifier)
        // Made here rather than in the task, so a recorder started later is the later loop, and replaces this one.
        let iterator = notifier.events.makeAsyncIterator()
        let loop = Task {
            var iterator = iterator
            while let event = await iterator.next() {
                recorder.recorded.withLock { $0.append(event) }
            }
        }
        recorder.loop.withLock { $0 = loop }
        return recorder
    }

    /// The events handled so far, in order.
    var events: [NotificationEvent] {
        recorded.withLock { $0 }
    }

    /// Ends the loop.
    func stop() {
        loop.withLock { $0 }?.cancel()
    }

    /// Returns once the loop has ended: stopped, replaced by another, or its notifier gone.
    func ended() async {
        await loop.withLock { $0 }?.value
    }
}

extension InMemoryLogSink {
    /// Waits until a notifier writing here has logged `count` notifications waiting for an earlier one with their
    /// identifier to reach the system: true once it has, false if the test is cancelled first, as at its time limit.
    func waitForQueuedAdditions(_ count: Int) async -> Bool {
        await eventually { entries.filter { $0.message.hasPrefix("Waiting for an earlier") }.count >= count }
    }
}

/// An in-memory scheduler a test can hold additions at, until it lets them through, and that counts the times the
/// categories are set.
final class TestScheduler: NotificationScheduler {
    let inner: InMemoryNotificationScheduler

    private struct State {
        var isHolding: Bool
        var held: [CheckedContinuation<Void, Never>] = []
        var heldWaiters = CountWaiters()
        var categoryUpdates = 0
    }

    private let state: Mutex<State>

    /// Creates a scheduler that holds additions when `isHolding` is true.
    init(isHolding: Bool = false, inner: InMemoryNotificationScheduler = InMemoryNotificationScheduler()) {
        self.inner = inner
        state = Mutex(State(isHolding: isHolding))
    }

    /// How many times the categories were set.
    var categoryUpdates: Int {
        state.withLock { $0.categoryUpdates }
    }

    /// Lets every held addition through, and the ones after them.
    func letAdditionsThrough() {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        for addition in held {
            addition.resume()
        }
    }

    /// Returns once at least `count` additions are held, or early if the waiting task is cancelled.
    func waitForHeldAdditions(_ count: Int) async {
        let id = state.withLock { $0.heldWaiters.makeID() }
        await CountWaiters.wait { continuation in
            state.withLock { state in
                guard !Task.isCancelled, state.held.count < count else { return false }
                state.heldWaiters.add(continuation, id: id, count: count)
                return true
            }
        } dequeue: {
            self.state.withLock { $0.heldWaiters.remove(id) }
        }
    }

    private func waitUntilLetThrough() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let (passes, ready) = state.withLock { state -> (Bool, [CheckedContinuation<Void, Never>]) in
                guard state.isHolding else { return (true, []) }
                state.held.append(continuation)
                return (false, state.heldWaiters.takeReady(reaching: state.held.count))
            }
            ready.forEach { $0.resume() }
            if passes {
                continuation.resume()
            }
        }
    }

    var authorization: NotificationAuthorization {
        get async { await inner.authorization }
    }

    func requestAuthorization(
        _ options: NotificationAuthorization.Options
    ) async throws(NotificationError) -> NotificationAuthorization {
        try await inner.requestAuthorization(options)
    }

    func setCategories(_ categories: [NotificationCategory]) {
        state.withLock { $0.categoryUpdates += 1 }
        inner.setCategories(categories)
    }

    func add(_ request: NotificationRequest) async throws(NotificationError) {
        await waitUntilLetThrough()
        try await inner.add(request)
    }

    func pendingRequests() async -> [NotificationRequest] {
        await inner.pendingRequests()
    }

    func deliveredNotifications() async -> [DeliveredNotification] {
        await inner.deliveredNotifications()
    }

    func removePendingRequests(_ ids: [String]) {
        inner.removePendingRequests(ids)
    }

    func removeDeliveredNotifications(_ ids: [String]) {
        inner.removeDeliveredNotifications(ids)
    }

    func removeAll() {
        inner.removeAll()
    }

    func setBadgeCount(_ count: Int) async throws(NotificationError) {
        try await inner.setBadgeCount(count)
    }

    func setDelegate(_ delegate: (any NotificationSchedulerDelegate)?) {
        inner.setDelegate(delegate)
    }
}
