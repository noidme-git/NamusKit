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
///     NotificationContent(title: "Sam", body: "Lunch?", threadIdentifier: "chat-7", categoryIdentifier: "message"),
///     id: "message-42"
/// )
/// ```
///
/// Given a ``MuteList``, the notifier follows the list's ``MutePolicy`` for a notification in a muted thread: by
/// default it holds back one that would arrive while the mute lasts, and shows nothing for one that arrives while the
/// app is in the foreground, but lets time-sensitive and critical ones through. A ``PresentationPolicy`` decides how
/// to show the notifications that arrive in the foreground otherwise.
///
/// A mute can't silence what the system delivers while the app is in the background, which it does without asking the
/// app: a notification that may arrive after the mute ends, such as a repeating one, is scheduled as given and arrives
/// as usual in the background, even while the mute lasts.
///
/// Notifications with the same identifier reach the scheduler one at a time, in the order they were scheduled, so the
/// last one scheduled is the one that shows. A notification removed while it's still being scheduled doesn't appear
/// afterwards: ``remove(_:)``, ``removeDelivered(inThread:)`` and ``removeAll()`` take down what was on its way when
/// they were called.
public actor Notifier {
    /// What the person does with the app's notifications, for one place in the app to handle.
    public nonisolated let events: NotificationEvents

    private let scheduler: any NotificationScheduler
    private let mutes: MuteList?
    private let responder: Responder
    private let now: @Sendable () -> Date
    private let log: Log

    /// The categories set last, so setting the same ones again does nothing.
    private var categories: Set<NotificationCategory>?
    /// The notifications on their way to the scheduler, by the number each was given as it began.
    private var additions: [Int: Addition] = [:]
    /// The numbers of each identifier's additions on their way, in the order they began. Only the first goes to the
    /// scheduler; the others wait for it, so the one scheduled last lands last.
    private var additionOrder: [String: [Int]] = [:]
    /// The additions waiting for an earlier one with their identifier to finish, by number.
    private var waitingAdditions: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextAddition = 0

    /// Creates a notifier, which becomes the scheduler's delegate.
    ///
    /// - Parameters:
    ///   - scheduler: Shows the notifications: ``SystemNotificationScheduler`` in the app.
    ///   - mutes: The threads whose notifications the person has muted, and what a mute does to them; nil for none.
    ///   - presentation: How to show a notification that arrives while the app is in the foreground.
    ///   - responseTimeLimit: How long the system waits for the app to handle an event before it's told the event
    ///     was handled anyway. The system gives an app about 30 seconds in the background, so keep it under that.
    ///   - clock: The clock that times the time limit.
    ///   - now: The clock that says when a scheduled notification arrives, to compare with when a mute ends.
    ///   - log: Where the notifier notes what it does, with identifiers redacted and never any text.
    public init(
        scheduler: any NotificationScheduler,
        mutes: MuteList? = nil,
        presentation: PresentationPolicy = .standard,
        responseTimeLimit: Duration = .seconds(25),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "notifications"
        let channel = EventChannel()
        let responder = Responder(
            channel: channel,
            mutes: mutes,
            policy: presentation,
            timeLimit: responseTimeLimit,
            sleep: { try await clock.sleep(for: $0) },
            log: log
        )
        scheduler.setDelegate(responder)
        self.events = NotificationEvents(channel)
        self.scheduler = scheduler
        self.mutes = mutes
        self.responder = responder
        self.now = now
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
            log.info("Asked to show notifications: \(public: String(describing: authorization))")
            return authorization
        } catch {
            log.warning("Couldn't ask to show notifications: \(error)")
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
        log.debug("Set \(unique.count) notification categories")
    }

    // MARK: Scheduling

    /// Schedules a notification, replacing any scheduled or delivered one with the same identifier.
    ///
    /// In a thread the ``MuteList`` has muted, the list's ``MutePolicy`` decides what becomes of a notification that
    /// arrives while the mute lasts: one due at once, or after an interval or at a date before the mute ends. It's
    /// scheduled as given, scheduled quietly, or held back, and the outcome says which. A notification that may arrive
    /// after the mute ends, such as a repeating one or one matched on the calendar, is scheduled as given.
    ///
    /// When notifications with the same identifier are scheduled at once, they reach the system in the order they were
    /// scheduled, so the last one shows.
    ///
    /// - Parameters:
    ///   - content: What it shows.
    ///   - id: Identifies it, so it can be replaced or removed later.
    ///   - trigger: When it's delivered; at once by default.
    /// - Returns: Whether it was scheduled as given, scheduled quietly or held back, by a mute on its thread.
    /// - Throws: ``NotificationError/emptyContent`` when it has no title, subtitle or body;
    ///   ``NotificationError/invalidTrigger`` when the trigger can never fire; and what the system reports when it
    ///   refuses it.
    @discardableResult
    public func schedule(
        _ content: NotificationContent,
        id: String,
        trigger: NotificationTrigger = .immediately
    ) async throws(NotificationError) -> SchedulingOutcome {
        try content.validate()
        try trigger.validate()
        let date = now()
        let outcome = muteOutcome(for: content, trigger: trigger, at: date)
        guard outcome != .heldBack else {
            log.debug("Held back \(redacted: id): its thread is muted when it arrives")
            return .heldBack
        }
        let request = NotificationRequest(
            id: id,
            content: outcome == .scheduledQuietly ? content.quieted : content,
            trigger: trigger
        )
        let number = beginAddition(request, at: date)
        defer { endAddition(number) }
        if additionOrder[id]?.first != number {
            // An earlier addition with this identifier is on its way: this one lands after it, and replaces it.
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                waitingAdditions[number] = continuation
            }
        }
        if additions[number]?.isRemoved != true {
            do {
                try await scheduler.add(request)
            } catch {
                log.warning("Couldn't schedule \(redacted: id): \(error)")
                throw error
            }
        }
        if additions[number]?.isRemoved == true {
            // A removal covered it on its way. Take down the identifier, as the removal would have done had this
            // addition landed first: what it landed as, and what it replaced.
            scheduler.removePendingRequests([id])
            scheduler.removeDeliveredNotifications([id])
            log.notice("Took down \(redacted: id): it was removed while it was being scheduled")
        } else {
            log.debug("Scheduled \(redacted: id)")
        }
        return outcome
    }

    /// Removes the notifications with these identifiers: cancels those scheduled, and takes those delivered out of
    /// Notification Center.
    public func remove(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        let removed = Set(ids)
        markRemoved { removed.contains($0.id) }
        scheduler.removePendingRequests(ids)
        scheduler.removeDeliveredNotifications(ids)
        log.debug("Removed \(ids.count) notifications")
    }

    /// Takes the delivered notifications in a thread out of Notification Center, such as when the person opens the
    /// conversation they're about. Notifications scheduled for later stay.
    public func removeDelivered(inThread thread: String) async {
        markRemoved { $0.thread == thread && $0.isDueAtOnce }
        let delivered = await scheduler.deliveredNotifications()
        let ids = delivered.filter { $0.content.threadIdentifier == thread }.map(\.id)
        scheduler.removeDeliveredNotifications(ids)
        log.debug("Removed \(ids.count) delivered notifications from a thread")
    }

    /// Cancels every scheduled notification and takes every delivered one out of Notification Center.
    public func removeAll() {
        markRemoved { _ in true }
        scheduler.removeAll()
        log.info("Removed every notification")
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

    // MARK: Mutes

    /// What the mute on its thread does to a notification scheduled at `date`: ``SchedulingOutcome/scheduled`` when
    /// the thread isn't muted when it arrives, or when it may arrive after the mute ends.
    private func muteOutcome(
        for content: NotificationContent,
        trigger: NotificationTrigger,
        at date: Date
    ) -> SchedulingOutcome {
        guard let delivery = trigger.deliveryDate(scheduledAt: date),
              let mute = mutes?.activeMute(on: content),
              delivery < mute.end else {
            return .scheduled
        }
        switch mute.effect {
        case .deliver:
            return .scheduled
        case .quiet:
            return .scheduledQuietly
        case .holdBack:
            return .heldBack
        }
    }

    // MARK: Additions on their way

    private struct Addition {
        let id: String
        let thread: String?
        let isDueAtOnce: Bool
        /// Whether a removal was called while it was on its way, so it mustn't stay.
        var isRemoved = false
    }

    private func beginAddition(_ request: NotificationRequest, at date: Date) -> Int {
        let number = nextAddition
        nextAddition += 1
        additions[number] = Addition(
            id: request.id,
            thread: request.content.threadIdentifier,
            isDueAtOnce: request.trigger.isDue(at: date)
        )
        additionOrder[request.id, default: []].append(number)
        return number
    }

    /// Forgets a finished addition, and lets the next one with its identifier go to the scheduler.
    private func endAddition(_ number: Int) {
        guard let addition = additions.removeValue(forKey: number) else { return }
        var order = additionOrder.removeValue(forKey: addition.id) ?? []
        order.removeAll { $0 == number }
        guard let next = order.first else { return }
        additionOrder[addition.id] = order
        waitingAdditions.removeValue(forKey: next)?.resume()
    }

    private func markRemoved(where isRemoved: (Addition) -> Bool) {
        for (number, addition) in additions where isRemoved(addition) {
            additions[number]?.isRemoved = true
        }
    }
}

/// The notifier's side of the scheduler: it decides how notifications arriving in the foreground are shown, and
/// passes the person's responses to the notifier's events, waiting until the app has handled each.
private final class Responder: NotificationSchedulerDelegate {
    private let channel: EventChannel
    private let mutes: MuteList?
    private let policy: Mutex<PresentationPolicy>
    private let timeLimit: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let log: Log

    init(
        channel: EventChannel,
        mutes: MuteList?,
        policy: PresentationPolicy,
        timeLimit: Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        log: Log
    ) {
        self.channel = channel
        self.mutes = mutes
        self.policy = Mutex(policy)
        self.timeLimit = timeLimit
        self.sleep = sleep
        self.log = log
    }

    func setPolicy(_ policy: PresentationPolicy) {
        self.policy.withLock { $0 = policy }
    }

    /// Ends the events: a loop over them finishes once it has had those already waiting.
    func finish() {
        channel.finish()
    }

    func presentation(for notification: DeliveredNotification) async -> ForegroundPresentation {
        let effect = mutes?.effect(on: notification.content) ?? .deliver
        if effect == .holdBack {
            log.debug("Showed nothing for \(redacted: notification.id): its thread is muted")
            return []
        }
        let policy = self.policy.withLock { $0 }
        let presentation = await policy.presentation(for: notification)
        // Quiet: in the notification list, counted in the badge, but without a banner or a sound.
        return effect == .quiet ? presentation.intersection([.list, .badge]) : presentation
    }

    func handle(_ event: NotificationEvent) async {
        guard let event = event.normalized() else {
            log.debug("Ignored a text action sent empty")
            return
        }
        let handling = EventHandling()
        guard channel.send(EventDelivery(event: event, handling: handling)) else {
            return
        }
        log.debug("Received an event: \(public: event.kind)")
        let timer = Task { [sleep, timeLimit, log] in
            do {
                try await sleep(timeLimit)
            } catch {
                return
            }
            if handling.finish() {
                log.warning("Told the system an event was handled: the time limit ran out before the app was done")
            }
        }
        await handling.wait()
        timer.cancel()
    }
}
