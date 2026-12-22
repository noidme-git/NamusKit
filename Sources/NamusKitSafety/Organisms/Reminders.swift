import NamusKitCore
import NamusKitNotifications

/// Safety reminders as local notifications, such as "Time to check in" or "Charge your phone before you leave",
/// scheduled through the app's ``Notifier`` and kept apart from its other notifications.
///
/// Every reminder's identifier is given a prefix of its own on the way to the notifier, so ``removeAll()`` and
/// ``pending()`` see only the kit's reminders, whatever else the app schedules. The system keeps scheduled
/// notifications while the app isn't running, so a reminder shows even if the app was closed.
///
/// ```swift
/// let reminders = Reminders(notifier: notifier, log: log)
/// var content = NotificationContent(title: "Leaving soon?", body: "Share your route with your family.")
/// content.interruptionLevel = .timeSensitive
/// try await reminders.schedule(content, id: "share-route", trigger: .calendar(matching: DateComponents(hour: 18)))
/// ```
///
/// A reminder's text shows on the lock screen: keep it general, and let the app open the details once unlocked.
public struct Reminders: Sendable {
    private let notifier: Notifier
    private let prefix: String
    private let log: Log

    /// Creates the reminders' service.
    ///
    /// - Parameters:
    ///   - notifier: The app's notifier, which schedules the notifications.
    ///   - prefix: What the kit puts before each reminder's identifier, to keep its reminders apart from the app's
    ///     other notifications; "safety." by default.
    ///   - log: Where the reminders' service writes each reminder scheduled, held back, refused or removed, under
    ///     "safety.reminders". Identifiers are redacted, and no text is ever written.
    public init(notifier: Notifier, prefix: String = "safety.", log: Log = .disabled) {
        var log = log
        log.category = "safety.reminders"
        self.notifier = notifier
        self.prefix = prefix
        self.log = log
    }

    /// Schedules a reminder, replacing any scheduled or delivered one with the same identifier.
    ///
    /// - Parameters:
    ///   - content: What the reminder shows.
    ///   - id: Identifies the reminder among the kit's, so it can be replaced or removed later.
    ///   - trigger: When it shows; at once by default.
    /// - Returns: Whether it was scheduled as given, scheduled quietly, or held back, as the notifier decides.
    /// - Throws: What the notifier throws: ``NotificationError/emptyContent``, ``NotificationError/invalidTrigger``,
    ///   or the system's refusal.
    @discardableResult
    public func schedule(
        _ content: NotificationContent,
        id: String,
        trigger: NotificationTrigger = .immediately
    ) async throws(NotificationError) -> SchedulingOutcome {
        let outcome: SchedulingOutcome
        do {
            outcome = try await notifier.schedule(content, id: prefix + id, trigger: trigger)
        } catch {
            log.error("Couldn't schedule reminder \(redacted: id): \(error)")
            throw error
        }
        switch outcome {
        case .scheduled:
            log.info("Scheduled reminder \(redacted: id)")
        case .scheduledQuietly:
            log.notice("Scheduled reminder \(redacted: id) quietly: its thread is muted")
        case .heldBack:
            log.notice("Reminder \(redacted: id) was held back: its thread is muted, or the app's data is being wiped")
        }
        return outcome
    }

    /// Removes the reminders with these identifiers: cancels those scheduled, and takes those delivered out of
    /// Notification Center.
    public func remove(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        await notifier.remove(ids.map { prefix + $0 })
        log.info("Removed \(ids.count) reminder(s)")
    }

    /// Removes every reminder the kit scheduled, and leaves the app's other notifications as they are.
    public func removeAll() async {
        let pending = await notifier.pendingRequests().map(\.id)
        let delivered = await notifier.deliveredNotifications().map(\.id)
        let ids = Set(pending + delivered).filter { $0.hasPrefix(prefix) }
        await notifier.remove(Array(ids))
        log.info("Removed every reminder: \(ids.count)")
    }

    /// The reminders scheduled and not yet delivered, with the identifiers they were scheduled with, as the system
    /// reads them back, which loses some detail: see ``NotificationScheduler/pendingRequests()``.
    public func pending() async -> [NotificationRequest] {
        let reminders = await notifier.pendingRequests().compactMap { request -> NotificationRequest? in
            guard let id = reminderID(ofNotification: request.id) else { return nil }
            var reminder = request
            reminder.id = id
            return reminder
        }
        log.debug("Read \(reminders.count) pending reminder(s)")
        return reminders
    }

    /// The identifier the reminder a notification shows was scheduled with, or nil when the notification isn't one of
    /// the kit's reminders.
    ///
    /// - Parameter id: The notification's identifier, as the notifier has it.
    func reminderID(ofNotification id: String) -> String? {
        guard id.hasPrefix(prefix) else { return nil }
        return String(id.dropFirst(prefix.count))
    }
}
