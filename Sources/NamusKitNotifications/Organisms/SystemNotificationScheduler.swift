import Foundation
import NamusKitCore
import Synchronization
import UserNotifications

/// The device's notification center, the system's `UNUserNotificationCenter`, as a ``NotificationScheduler``.
///
/// Make one in the app, not in an extension, and give it to a ``Notifier`` before the app finishes launching: in the
/// app delegate's `application(_:didFinishLaunchingWithOptions:)`, or the `App`'s initialiser. The notifier becomes
/// the system's delegate then, which it must be by the end of launch for a tap that launched the app to reach it.
///
/// ```swift
/// let notifier = Notifier(scheduler: SystemNotificationScheduler(log: log), mutes: mutes, log: log)
/// ```
public final class SystemNotificationScheduler: NotificationScheduler {
    // Apple documents the notification center as safe to use from any thread; it just isn't marked `Sendable`.
    private nonisolated(unsafe) let center: UNUserNotificationCenter
    /// The system holds its delegate weakly, so the scheduler keeps it.
    private let bridge: DelegateBridge
    private let log: Log

    /// Creates a scheduler for the app's notification center.
    ///
    /// - Parameter log: Where the scheduler notes what only it sees, under the "notifications.system" category:
    ///   becoming the system's delegate, what the system reports while nothing is there to handle it, and scheduled
    ///   notifications it can't describe. A ``Notifier`` logs everything it asks of the scheduler.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "notifications.system"
        center = .current()
        bridge = DelegateBridge(log: log)
        self.log = log
    }

    /// Whether the person lets the app show notifications, now.
    public var authorization: NotificationAuthorization {
        get async {
            NotificationAuthorization(await center.notificationSettings().authorizationStatus)
        }
    }

    /// Asks the person to let the app show notifications, unless they've already decided, and returns what they
    /// decided.
    ///
    /// - Throws: ``NotificationError/notAllowed`` when the app can't ask here.
    public func requestAuthorization(
        _ options: NotificationAuthorization.Options
    ) async throws(NotificationError) -> NotificationAuthorization {
        do {
            _ = try await center.requestAuthorization(options: UNAuthorizationOptions(options))
        } catch {
            throw NotificationError(systemError: error)
        }
        return await authorization
    }

    /// Replaces the app's categories with `categories`.
    public func setCategories(_ categories: [NotificationCategory]) {
        center.setNotificationCategories(Set(categories.uniquedByID().map(UNNotificationCategory.make)))
    }

    /// Schedules a notification, replacing any scheduled or delivered one with the same identifier.
    ///
    /// - Throws: ``NotificationError``: the trigger or the content is invalid, or the system refused it.
    public func add(_ request: NotificationRequest) async throws(NotificationError) {
        try request.content.validate()
        let systemRequest = UNNotificationRequest(
            identifier: request.id,
            content: UNMutableNotificationContent.make(request.content),
            trigger: try request.trigger.systemTrigger(now: Date())
        )
        do {
            try await center.add(systemRequest)
        } catch {
            throw NotificationError(systemError: error)
        }
    }

    /// The notifications scheduled and not yet delivered, except any with a trigger this kit doesn't describe, such
    /// as a location's.
    public func pendingRequests() async -> [NotificationRequest] {
        let system = await center.pendingNotificationRequests()
        let described = system.compactMap(NotificationRequest.init)
        let leftOut = system.count - described.count
        if leftOut > 0 {
            log.debug("Left out \(leftOut) pending notification(s) with triggers it can't describe")
        }
        return described
    }

    /// The notifications delivered and still showing in Notification Center, oldest first.
    public func deliveredNotifications() async -> [DeliveredNotification] {
        await center.deliveredNotifications().map(DeliveredNotification.init).sorted { $0.date < $1.date }
    }

    /// Cancels the scheduled notifications with these identifiers.
    public func removePendingRequests(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Takes the delivered notifications with these identifiers out of Notification Center.
    public func removeDeliveredNotifications(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Cancels every scheduled notification and takes every delivered one out of Notification Center.
    public func removeAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Sets the number on the app's icon; 0 removes it.
    ///
    /// - Throws: ``NotificationError`` when the system refused it.
    public func setBadgeCount(_ count: Int) async throws(NotificationError) {
        do {
            try await center.setBadgeCount(max(0, count))
        } catch {
            throw NotificationError(systemError: error)
        }
    }

    /// Sends notifications arriving in the foreground and the person's responses to `delegate`, which it holds
    /// weakly; nil stops it.
    ///
    /// The scheduler becomes the system's notification delegate the first time it's given one.
    public func setDelegate(_ delegate: (any NotificationSchedulerDelegate)?) {
        bridge.setTarget(delegate)
        if delegate != nil, center.delegate !== bridge {
            center.delegate = bridge
            log.debug("Became the system's notification delegate")
        }
    }
}

/// The system's notification delegate: it turns what the system reports into this kit's values and passes them to
/// the scheduler's delegate, answering the system once the delegate has.
private final class DelegateBridge: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let target = Mutex(WeakDelegate())
    private let log: Log

    init(log: Log) {
        self.log = log
    }

    func setTarget(_ delegate: (any NotificationSchedulerDelegate)?) {
        target.withLock { $0.delegate = delegate }
    }

    private var delegate: (any NotificationSchedulerDelegate)? {
        target.withLock { $0.delegate }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        guard let delegate else {
            log.warning("Showed nothing for a notification arriving in the foreground: nothing handles it")
            completionHandler([])
            return
        }
        let delivered = DeliveredNotification(notification)
        let reply = SystemCallback(completionHandler)
        Task {
            let presentation = await delegate.presentation(for: delivered)
            reply.call(UNNotificationPresentationOptions(presentation))
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        guard let delegate else {
            log.error("Dropped a response to a notification: nothing handles it")
            completionHandler()
            return
        }
        let event = NotificationEvent(response)
        let done = SystemCallback<Void> { _ in completionHandler() }
        Task {
            await delegate.handle(event)
            done.call(())
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        guard let delegate else {
            log.error("Dropped a request for the app's notification settings: nothing handles it")
            return
        }
        let event = NotificationEvent.settingsRequested(notification.map(DeliveredNotification.init))
        Task {
            await delegate.handle(event)
        }
    }
}
