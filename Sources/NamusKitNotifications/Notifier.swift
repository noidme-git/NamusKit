import Foundation
import NamusKitCore
import Synchronization

/// Shows an app's notifications and reports what the person does with them.
///
/// A notifier asks the person for permission, registers the app's categories, schedules, replaces and removes
/// notifications, sets the badge, and turns taps, actions and text replies into ``events``. It works through a
/// ``NotificationScheduler``: ``SystemNotificationScheduler`` in the app, ``InMemoryNotificationScheduler`` in tests.
///
/// Make one before the app finishes launching, so a tap that launched the app reaches it, and keep it for as long as
/// the app runs: the scheduler holds it only weakly.
///
/// ```swift
/// let mutes = MuteList(store: settings)
/// let notifier = Notifier(scheduler: SystemNotificationScheduler(), mutes: mutes, log: log)
/// await notifier.setCategories(registry.entries(of: NotificationCategory.self))
///
/// Task {
///     for await event in notifier.events {
///         await router.handle(event)
///     }
/// }
///
/// try await notifier.schedule(
///     NotificationContent(title: "Asha", body: "Lunch?", threadIdentifier: "chat-7", categoryIdentifier: "message"),
///     id: "message-42"
/// )
/// ```
///
/// Given a ``MuteList``, the notifier schedules nothing in a muted thread, and shows nothing for a notification in one
/// that arrives while the app is in the foreground. A ``PresentationPolicy`` decides how to show the others.
///
/// A notification removed while it's still being scheduled doesn't appear afterwards: ``remove(_:)``,
/// ``removeDelivered(inThread:)`` and ``removeAll()`` take down what was on its way when they were called.
public actor Notifier {
    /// What the person does with the app's notifications, for one place in the app to handle.
    public nonisolated let events: NotificationEvents

    private let scheduler: any NotificationScheduler
    private let mutes: MuteList?
    private let responder: Responder
    private let log: Log?

    /// The categories set last, so setting the same ones again does nothing.
    private var categories: Set<NotificationCategory>?
    /// The notifications on their way to the scheduler, by the number each was given.
    private var additions: [Int: Addition] = [:]
    /// The additions removed while they were on their way, which are taken down once the scheduler has them.
    private var removedAdditions: Set<Int> = []
    /// The latest addition of each identifier on its way: only it may take its notification down.
    private var latestAddition: [String: Int] = [:]
    private var nextAddition = 0

    /// Creates a notifier, which becomes the scheduler's delegate.
    ///
    /// - Parameters:
    ///   - scheduler: Shows the notifications: ``SystemNotificationScheduler`` in the app.
    ///   - mutes: The threads whose notifications the person has muted, or nil for none.
    ///   - presentation: How to show a notification that arrives while the app is in the foreground.
    ///   - responseTimeLimit: How long the system waits for the app to handle an event before it's told the event
    ///     was handled anyway. The system gives an app about 30 seconds in the background, so keep it under that.
    ///   - clock: The clock that times the time limit.
    ///   - log: Where the notifier notes what it does, with identifiers redacted and never any text.
    public init(
        scheduler: any NotificationScheduler,
        mutes: MuteList? = nil,
        presentation: PresentationPolicy = .standard,
        responseTimeLimit: Duration = .seconds(25),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log? = nil
    ) {
        let (deliveries, continuation) = AsyncStream<EventDelivery>.makeStream()
        let responder = Responder(
            continuation: continuation,
            mutes: mutes,
            policy: presentation,
            timeLimit: responseTimeLimit,
            sleep: { try await clock.sleep(for: $0) },
            log: log
        )
        scheduler.setDelegate(responder)
        self.events = NotificationEvents(deliveries)
        self.scheduler = scheduler
        self.mutes = mutes
        self.responder = responder
        self.log = log
    }

    deinit {
        responder.finish()
    }

    // MARK: Permission

    /// Whether the person lets the app show notifications, now.
    public var authorization: NotificationAuthorization {
        get async {
            await scheduler.authorization
        }
    }

    /// Asks the person to let the app show notifications, unless they've already decided, and returns what they
    /// decided.
    ///
    /// The system asks only once; later calls return the person's answer without asking. With
    /// ``NotificationAuthorization/Options/provisional``, it doesn't ask at all, and returns
    /// ``NotificationAuthorization/provisional`` until the person decides.
    ///
    /// - Parameter options: What to ask for: alerts, sounds and badges by default.
    /// - Returns: Whether the person lets the app show notifications, after asking.
    /// - Throws: ``NotificationError/notAllowed`` when the app can't ask here.
    public func requestAuthorization(
        _ options: NotificationAuthorization.Options = .standard
    ) async throws(NotificationError) -> NotificationAuthorization {
        do {
            let authorization = try await scheduler.requestAuthorization(options)
            log?.info("Asked to show notifications: \(public: String(describing: authorization))")
            return authorization
        } catch {
            log?.warning("Couldn't ask to show notifications: \(error)")
            throw error
        }
    }

    // MARK: Categories

    /// Sets the app's categories, replacing the ones set before.
    ///
    /// The system keeps one set of categories for the whole app, so set every category together, once at each launch,
    /// whether or not the person has allowed notifications yet. Categories with the same identifier count once, the
    /// last one winning, as do actions in a category. Setting the same categories again does nothing.
    public func setCategories(_ categories: [NotificationCategory]) {
        let unique = categories.uniquedByID().map { $0.uniquingActions() }
        guard Set(unique) != self.categories else { return }
        self.categories = Set(unique)
        scheduler.setCategories(unique)
        log?.debug("Set \(unique.count) notification categories")
    }

    // MARK: Scheduling

    /// Schedules a notification, replacing any scheduled or delivered one with the same identifier.
    ///
    /// Nothing is scheduled when the content's thread is muted.
    ///
    /// - Parameters:
    ///   - content: What it shows.
    ///   - id: Identifies it, so it can be replaced or removed later.
    ///   - trigger: When it's delivered; at once by default.
    /// - Throws: ``NotificationError/emptyContent`` when it has no title, subtitle or body;
    ///   ``NotificationError/invalidTrigger`` when the trigger can never fire; and what the system reports when it
    ///   refuses it.
    public func schedule(
        _ content: NotificationContent,
        id: String,
        trigger: NotificationTrigger = .immediately
    ) async throws(NotificationError) {
        try content.validate()
        try trigger.validate()
        if let thread = content.threadIdentifier, mutes?.isMuted(thread) == true {
            log?.debug("Held back \(redacted: id): its thread is muted")
            return
        }
        let number = beginAddition(id: id, content: content, trigger: trigger)
        defer { endAddition(number) }
        do {
            try await scheduler.add(NotificationRequest(id: id, content: content, trigger: trigger))
        } catch {
            log?.warning("Couldn't schedule \(redacted: id): \(error)")
            throw error
        }
        if removedAdditions.contains(number), latestAddition[id] == number {
            scheduler.removePendingRequests([id])
            scheduler.removeDeliveredNotifications([id])
            log?.notice("Took down \(redacted: id): it was removed while it was being scheduled")
        } else {
            log?.debug("Scheduled \(redacted: id)")
        }
    }

    /// Removes the notifications with these identifiers: cancels those scheduled, and takes those delivered out of
    /// Notification Center.
    public func remove(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let removed = Set(ids)
        markRemoved { removed.contains($0.id) }
        scheduler.removePendingRequests(ids)
        scheduler.removeDeliveredNotifications(ids)
        log?.debug("Removed \(ids.count) notifications")
    }

    /// Takes the delivered notifications in a thread out of Notification Center, such as when the person opens the
    /// conversation they're about. Notifications scheduled for later stay.
    public func removeDelivered(inThread thread: String) async {
        markRemoved { $0.thread == thread && $0.isDueAtOnce }
        let delivered = await scheduler.deliveredNotifications()
        let ids = delivered.filter { $0.content.threadIdentifier == thread }.map(\.id)
        scheduler.removeDeliveredNotifications(ids)
        log?.debug("Removed \(ids.count) delivered notifications from a thread")
    }

    /// Cancels every scheduled notification and takes every delivered one out of Notification Center.
    public func removeAll() {
        markRemoved { _ in true }
        scheduler.removeAll()
        log?.info("Removed every notification")
    }

    /// The notifications scheduled and not yet delivered.
    public func pendingRequests() async -> [NotificationRequest] {
        await scheduler.pendingRequests()
    }

    /// The notifications delivered and still showing in Notification Center, oldest first.
    public func deliveredNotifications() async -> [DeliveredNotification] {
        await scheduler.deliveredNotifications()
    }

    // MARK: Badge

    /// Sets the number on the app's icon; 0, or a number below it, removes it.
    ///
    /// - Throws: ``NotificationError`` when the system refused it.
    public func setBadgeCount(_ count: Int) async throws(NotificationError) {
        try await scheduler.setBadgeCount(max(0, count))
    }

    // MARK: Foreground presentation

    /// Replaces the policy that decides how to show a notification arriving while the app is in the foreground.
    public nonisolated func setPresentationPolicy(_ policy: PresentationPolicy) {
        responder.setPolicy(policy)
    }

    // MARK: Data wipe

    /// Adds the notifier's step to a data wipe. It runs first, so nothing personal stays on the lock screen while the
    /// rest of the wipe runs: it cancels every scheduled notification, takes every delivered one down, including those
    /// still on their way, and removes the badge.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("notifications", phase: .stop) { [self] in
            await removeAll()
            // A badge holds no more than a number: a refusal, such as when badges aren't allowed, mustn't keep the
            // wipe pending.
            try? await setBadgeCount(0)
        })
    }

    // MARK: Additions on their way

    private struct Addition {
        let id: String
        let thread: String?
        let isDueAtOnce: Bool
    }

    private func beginAddition(id: String, content: NotificationContent, trigger: NotificationTrigger) -> Int {
        let number = nextAddition
        nextAddition += 1
        additions[number] = Addition(
            id: id,
            thread: content.threadIdentifier,
            isDueAtOnce: trigger.isDue(at: .distantPast)
        )
        latestAddition[id] = number
        return number
    }

    private func endAddition(_ number: Int) {
        guard let addition = additions.removeValue(forKey: number) else { return }
        removedAdditions.remove(number)
        if latestAddition[addition.id] == number {
            latestAddition[addition.id] = nil
        }
    }

    private func markRemoved(where isRemoved: (Addition) -> Bool) {
        for (number, addition) in additions where isRemoved(addition) {
            removedAdditions.insert(number)
        }
    }
}

/// The notifier's side of the scheduler: it decides how notifications arriving in the foreground are shown, and
/// passes the person's responses to the notifier's events, waiting until the app has handled each.
private final class Responder: NotificationSchedulerDelegate {
    private let continuation: AsyncStream<EventDelivery>.Continuation
    private let mutes: MuteList?
    private let policy: Mutex<PresentationPolicy>
    private let timeLimit: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let log: Log?

    init(
        continuation: AsyncStream<EventDelivery>.Continuation,
        mutes: MuteList?,
        policy: PresentationPolicy,
        timeLimit: Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        log: Log?
    ) {
        self.continuation = continuation
        self.mutes = mutes
        self.policy = Mutex(policy)
        self.timeLimit = timeLimit
        self.sleep = sleep
        self.log = log
    }

    func setPolicy(_ policy: PresentationPolicy) {
        self.policy.withLock { $0 = policy }
    }

    /// Ends the events: the loop over them finishes once it has had those already waiting.
    func finish() {
        continuation.finish()
    }

    func presentation(for notification: DeliveredNotification) async -> ForegroundPresentation {
        if let thread = notification.content.threadIdentifier, mutes?.isMuted(thread) == true {
            log?.debug("Showed nothing for \(redacted: notification.id): its thread is muted")
            return []
        }
        let policy = self.policy.withLock { $0 }
        return await policy.presentation(for: notification)
    }

    func handle(_ event: NotificationEvent) async {
        guard let event = event.normalized() else {
            log?.debug("Ignored a text action sent empty")
            return
        }
        let handling = EventHandling()
        guard case .enqueued = continuation.yield(EventDelivery(event: event, handling: handling)) else {
            return
        }
        log?.debug("Received an event: \(public: event.kind)")
        let timer = Task { [sleep, timeLimit, log] in
            do {
                try await sleep(timeLimit)
            } catch {
                return
            }
            if handling.finish() {
                log?.warning("Told the system an event was handled: the time limit ran out before the app was done")
            }
        }
        await handling.wait()
        timer.cancel()
    }
}
