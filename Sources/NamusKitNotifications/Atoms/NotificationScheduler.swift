/// The system service that shows an app's notifications: it asks the person for permission, keeps the categories,
/// schedules and removes notifications, sets the badge, and reports what the person does with them.
///
/// ``SystemNotificationScheduler`` is the device's notification center; ``InMemoryNotificationScheduler`` stands in
/// for it in tests. Apps work through a ``Notifier`` made with one of them, rather than calling a scheduler directly.
///
/// The methods mirror the system's: each does exactly one thing, without the rules a ``Notifier`` adds, such as mutes.
public protocol NotificationScheduler: Sendable {
    /// Whether the person lets the app show notifications, now.
    var authorization: NotificationAuthorization { get async }

    /// Asks the person to let the app show notifications, unless they've already decided, and returns what they
    /// decided.
    ///
    /// - Parameter options: What to ask for.
    /// - Returns: Whether the person lets the app show notifications, after asking.
    /// - Throws: ``NotificationError/notAllowed`` when the app can't ask here.
    func requestAuthorization(_ options: NotificationAuthorization.Options) async throws(NotificationError)
        -> NotificationAuthorization

    /// Replaces the app's categories with `categories`.
    func setCategories(_ categories: [NotificationCategory])

    /// Schedules a notification, replacing any scheduled or delivered one with the same identifier.
    ///
    /// - Throws: ``NotificationError``: the trigger or the content is invalid, or the system refused it.
    func add(_ request: NotificationRequest) async throws(NotificationError)

    /// The notifications scheduled and not yet delivered.
    ///
    /// The system reads them back with less detail than they were scheduled with: a
    /// ``NotificationTrigger/after(_:repeats:)`` that doesn't repeat comes back as the ``NotificationTrigger/date(_:)``
    /// it delivers at, any sound as
    /// ``NotificationSound/default``, and the user info without nulls. Notifications with triggers this kit doesn't
    /// describe, such as a location's, are left out.
    func pendingRequests() async -> [NotificationRequest]

    /// The notifications delivered and still showing in Notification Center, oldest first, read back with less detail
    /// as ``pendingRequests()`` describes.
    func deliveredNotifications() async -> [DeliveredNotification]

    /// Cancels the scheduled notifications with these identifiers.
    func removePendingRequests(_ ids: [String])

    /// Takes the delivered notifications with these identifiers out of Notification Center.
    func removeDeliveredNotifications(_ ids: [String])

    /// Cancels every scheduled notification and takes every delivered one out of Notification Center.
    func removeAll()

    /// Sets the number on the app's icon; 0 removes it.
    ///
    /// - Throws: ``NotificationError`` when the system refused it.
    func setBadgeCount(_ count: Int) async throws(NotificationError)

    /// Sends what the system reports while the app runs, notifications arriving in the foreground and the person's
    /// responses, to `delegate`; nil stops it. The scheduler holds its delegate weakly.
    func setDelegate(_ delegate: (any NotificationSchedulerDelegate)?)
}

/// Receives what the system reports while the app runs: notifications arriving while the app is in the foreground,
/// and what the person does with notifications.
///
/// A ``Notifier`` sets its own delegate on the scheduler it's given, and keeps it. A scheduler of your own holds its
/// delegate weakly and calls these methods as the system reports.
public protocol NotificationSchedulerDelegate: AnyObject, Sendable {
    /// How to show `notification`, which arrived while the app is in the foreground.
    func presentation(for notification: DeliveredNotification) async -> ForegroundPresentation

    /// Handles something the person did with a notification, and returns once it's handled: the system may suspend
    /// the app as soon as it returns.
    func handle(_ event: NotificationEvent) async
}
