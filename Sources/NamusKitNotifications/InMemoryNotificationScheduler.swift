import Foundation
import Synchronization

/// A stand-in for the device's notification center in tests: it keeps what's scheduled and delivered in memory, and
/// lets a test answer the permission prompt and act as the person tapping, choosing actions and dismissing.
///
/// ```swift
/// @Test func aMessageNotificationOpensItsChat() async throws {
///     let scheduler = InMemoryNotificationScheduler()
///     let notifier = Notifier(scheduler: scheduler)
///     let app = ChatApp(notifier: notifier)
///
///     try await app.receive(message)
///     #expect(scheduler.delivered.map(\.content.title) == ["Sam"])
///
///     await scheduler.open(scheduler.delivered[0].id)
///     #expect(app.openChat == message.chat)
/// }
/// ```
///
/// It behaves as the system does where tests depend on it: scheduling replaces a notification with the same
/// identifier, one due at once is delivered at once, the person is asked for permission only once, with a
/// provisional request answered without asking, and what it keeps reads back with the detail the system's does, as
/// ``NotificationScheduler/pendingRequests()`` describes. It doesn't check the permission before delivering; set
/// ``failure`` to make it refuse.
///
/// Like the system, it waits for the app to handle each response, so loop over the notifier's events while a test
/// responds, as the app does; without a loop, a response waits for the notifier's time limit, which a test can make
/// short with its own clock.
public final class InMemoryNotificationScheduler: NotificationScheduler {
    private struct State {
        var authorization: NotificationAuthorization
        var answer: NotificationAuthorization
        var failure: NotificationError?
        var authorizationRequests: [NotificationAuthorization.Options] = []
        var categories: [NotificationCategory] = []
        var pending: [NotificationRequest] = []
        var delivered: [DeliveredNotification] = []
        var badgeCount = 0
        var delegate = WeakDelegate()
    }

    private let state: Mutex<State>
    private let now: @Sendable () -> Date

    /// Creates a scheduler.
    ///
    /// - Parameters:
    ///   - authorization: Whether the person lets the app show notifications at the start.
    ///   - answer: What the person answers when asked: ``NotificationAuthorization/authorized`` or
    ///     ``NotificationAuthorization/denied``.
    ///   - now: The clock that dates deliveries and says whether a date has passed.
    public init(
        authorization: NotificationAuthorization = .notDetermined,
        answer: NotificationAuthorization = .authorized,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        state = Mutex(State(authorization: authorization, answer: answer))
        self.now = now
    }

    // MARK: Setting it up

    /// What the person answers when asked for permission.
    public var answer: NotificationAuthorization {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    /// The error every call that can fail throws, or nil for none: ``NotificationError/notAllowed`` stands for a
    /// person who turned notifications off.
    public var failure: NotificationError? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }

    // MARK: What the app did

    /// The options of every permission request, in order.
    public var authorizationRequests: [NotificationAuthorization.Options] {
        state.withLock { $0.authorizationRequests }
    }

    /// The categories set last.
    public var categories: [NotificationCategory] {
        state.withLock { $0.categories }
    }

    /// The notifications scheduled and not yet delivered, in the order they were scheduled.
    public var pending: [NotificationRequest] {
        state.withLock { $0.pending }
    }

    /// The notifications delivered and not taken down, oldest first.
    public var delivered: [DeliveredNotification] {
        state.withLock { $0.delivered }
    }

    /// The number on the app's icon; 0 for none.
    public var badgeCount: Int {
        state.withLock { $0.badgeCount }
    }

    // MARK: NotificationScheduler

    /// Whether the person lets the app show notifications, now.
    public var authorization: NotificationAuthorization {
        get async {
            state.withLock { $0.authorization }
        }
    }

    /// Records the request and, unless the person has already decided, answers with ``answer``; a provisional
    /// request is answered ``NotificationAuthorization/provisional`` without asking.
    ///
    /// - Throws: ``failure``, when it's set.
    public func requestAuthorization(
        _ options: NotificationAuthorization.Options
    ) async throws(NotificationError) -> NotificationAuthorization {
        let failure = state.withLock { state in
            state.authorizationRequests.append(options)
            return state.failure
        }
        if let failure {
            throw failure
        }
        return state.withLock { state in
            switch state.authorization {
            case .notDetermined where options.contains(.provisional):
                state.authorization = .provisional
            case .notDetermined, .provisional:
                if !options.contains(.provisional) {
                    state.authorization = state.answer
                }
            case .authorized, .denied:
                break
            }
            return state.authorization
        }
    }

    /// Replaces the categories.
    public func setCategories(_ categories: [NotificationCategory]) {
        state.withLock { $0.categories = categories }
    }

    /// Schedules a notification, replacing any with the same identifier; one due at once is delivered at once. It's
    /// kept as the system reads it back: an interval that doesn't repeat becomes the date it delivers at.
    ///
    /// - Throws: ``NotificationError`` when the trigger or the content is invalid, as the system's would, and
    ///   ``failure``, when it's set.
    public func add(_ request: NotificationRequest) async throws(NotificationError) {
        try request.content.validate()
        try request.trigger.validate()
        if let failure {
            throw failure
        }
        let date = now()
        let content = request.content.readBack
        state.withLock { state in
            state.pending.removeAll { $0.id == request.id }
            if request.trigger.isDue(at: date) {
                state.delivered.removeAll { $0.id == request.id }
                state.delivered.append(DeliveredNotification(id: request.id, content: content, date: date))
            } else {
                let trigger = request.trigger.readBack(scheduledAt: date)
                state.pending.append(NotificationRequest(id: request.id, content: content, trigger: trigger))
            }
        }
    }

    /// The notifications scheduled and not yet delivered.
    public func pendingRequests() async -> [NotificationRequest] {
        pending
    }

    /// The notifications delivered and not taken down, oldest first.
    public func deliveredNotifications() async -> [DeliveredNotification] {
        delivered
    }

    /// Cancels the scheduled notifications with these identifiers.
    public func removePendingRequests(_ ids: [String]) {
        let removed = Set(ids)
        state.withLock { $0.pending.removeAll { removed.contains($0.id) } }
    }

    /// Takes down the delivered notifications with these identifiers.
    public func removeDeliveredNotifications(_ ids: [String]) {
        let removed = Set(ids)
        state.withLock { $0.delivered.removeAll { removed.contains($0.id) } }
    }

    /// Cancels every scheduled notification and takes down every delivered one.
    public func removeAll() {
        state.withLock { state in
            state.pending = []
            state.delivered = []
        }
    }

    /// Sets the number on the app's icon.
    ///
    /// - Throws: ``failure``, when it's set.
    public func setBadgeCount(_ count: Int) async throws(NotificationError) {
        if let failure {
            throw failure
        }
        state.withLock { $0.badgeCount = max(0, count) }
    }

    /// Sends the simulated foreground arrivals and responses to `delegate`, which it holds weakly.
    public func setDelegate(_ delegate: (any NotificationSchedulerDelegate)?) {
        state.withLock { $0.delegate.delegate = delegate }
    }

    // MARK: Acting as the system and the person

    /// Delivers the scheduled notification with this identifier now, as its trigger would; a repeating one stays
    /// scheduled.
    ///
    /// - Returns: Whether a notification with the identifier was scheduled.
    @discardableResult
    public func deliver(_ id: String) -> Bool {
        let date = now()
        return state.withLock { state in
            guard let index = state.pending.firstIndex(where: { $0.id == id }) else { return false }
            let request = state.pending[index]
            if !request.trigger.repeats {
                state.pending.remove(at: index)
            }
            state.delivered.removeAll { $0.id == id }
            state.delivered.append(DeliveredNotification(id: id, content: request.content, date: date))
            return true
        }
    }

    /// Delivers a push from a server, as the system shows one while the app is in the background.
    public func receivePush(_ content: NotificationContent, id: String) {
        let push = DeliveredNotification(id: id, content: content.readBack, date: now(), isRemote: true)
        state.withLock { state in
            state.delivered.removeAll { $0.id == id }
            state.delivered.append(push)
        }
    }

    /// Asks the delegate how to show `notification`, as the system does when it arrives while the app is in the
    /// foreground. Without a delegate the system shows nothing, and so does this.
    public func present(_ notification: DeliveredNotification) async -> ForegroundPresentation {
        guard let delegate = state.withLock({ $0.delegate.delegate }) else { return [] }
        return await delegate.presentation(for: notification)
    }

    /// Acts as the person tapping the delivered notification with this identifier, which opens the app, and returns
    /// once the app has handled it.
    ///
    /// - Returns: Whether a notification with the identifier was delivered.
    @discardableResult
    public func open(_ id: String) async -> Bool {
        await respond(to: id) { .opened($0) }
    }

    /// Acts as the person choosing an action on the delivered notification with this identifier, with `text` typed
    /// into its text field, and returns once the app has handled it.
    ///
    /// - Returns: Whether a notification with the identifier was delivered.
    @discardableResult
    public func chooseAction(_ action: String, on id: String, text: String? = nil) async -> Bool {
        await respond(to: id) { .action(action, $0, text: text) }
    }

    /// Acts as the person dismissing the delivered notification with this identifier, and returns once the app has
    /// handled it. The system reports a dismissal only for a category that asks for it; this reports it whatever the
    /// category.
    ///
    /// - Returns: Whether a notification with the identifier was delivered.
    @discardableResult
    public func dismiss(_ id: String) async -> Bool {
        await respond(to: id) { .dismissed($0) }
    }

    /// Acts as the person asking for the app's notification settings: from the delivered notification with this
    /// identifier, or with nil, from the Settings app.
    public func openSettings(from id: String? = nil) async {
        let (notification, delegate) = state.withLock { state in
            (state.delivered.first { $0.id == id }, state.delegate.delegate)
        }
        await delegate?.handle(.settingsRequested(notification))
    }

    /// Takes the delivered notification down, as the system does once the person responds to it, and sends the
    /// response to the delegate.
    private func respond(to id: String, with event: (DeliveredNotification) -> NotificationEvent) async -> Bool {
        let found = state.withLock { state -> (DeliveredNotification, (any NotificationSchedulerDelegate)?)? in
            guard let index = state.delivered.firstIndex(where: { $0.id == id }) else { return nil }
            return (state.delivered.remove(at: index), state.delegate.delegate)
        }
        guard let found else { return false }
        let (notification, delegate) = found
        await delegate?.handle(event(notification))
        return true
    }
}

extension NotificationTrigger {
    /// Whether it delivers again and again.
    var repeats: Bool {
        switch self {
        case .after(_, let repeats), .calendar(_, let repeats): repeats
        case .immediately, .date: false
        }
    }
}
