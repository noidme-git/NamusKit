import Foundation

/// When a scheduled notification is delivered.
///
/// ```swift
/// let weekdayMornings = DateComponents(hour: 9, minute: 30)
/// try await notifier.schedule(reminder, id: "standup", trigger: .calendar(matching: weekdayMornings, repeats: true))
/// try await notifier.schedule(followUp, id: "follow-up", trigger: .after(.seconds(30 * 60)))
/// try await notifier.schedule(boarding, id: "boarding", trigger: .date(boardingTime))
/// ```
///
/// The system keeps at most 64 scheduled notifications for an app and drops the ones due last, so schedule what's
/// soon and top up later.
public enum NotificationTrigger: Sendable, Hashable {
    /// As soon as it's scheduled.
    case immediately

    /// Once `interval` has passed, or every `interval` when `repeats` is true. An interval that isn't positive
    /// delivers at once; a repeating one must be at least a minute.
    case after(Duration, repeats: Bool = false)

    /// At `date`, the same moment wherever the person is: changing time zone doesn't move it. A date that has passed
    /// delivers at once.
    case date(Date)

    /// When the date and time match `components` in the person's calendar and time zone, such as every day at 9:30
    /// when `repeats` is true. A time zone change moves it, as an alarm clock's would.
    case calendar(matching: DateComponents, repeats: Bool = false)

    /// The shortest interval the system repeats a notification at.
    static let shortestRepeatInterval = Duration.seconds(60)
}

extension NotificationTrigger {
    /// Checks that the trigger can fire.
    ///
    /// - Throws: ``NotificationError/invalidTrigger`` for a repeating interval shorter than a minute, or date
    ///   components that name no part of a date.
    func validate() throws(NotificationError) {
        switch self {
        case .immediately, .date:
            return
        case .after(let interval, let repeats):
            if repeats, interval < Self.shortestRepeatInterval {
                throw .invalidTrigger
            }
        case .calendar(let components, _):
            if !components.namesPartOfADate {
                throw .invalidTrigger
            }
        }
    }

    /// When it delivers its notification, scheduled at `date`; nil when it delivers more than once, or when the
    /// person's calendar decides, as for ``calendar(matching:repeats:)``.
    func deliveryDate(scheduledAt date: Date) -> Date? {
        switch self {
        case .immediately:
            date
        case .after(let interval, let repeats):
            repeats ? nil : date.addingTimeInterval(max(interval.timeInterval, 0))
        case .date(let deliveryDate):
            max(deliveryDate, date)
        case .calendar:
            nil
        }
    }

    /// Whether it delivers as soon as it's scheduled at `now`: immediately, after no time at all, or at a date that
    /// has passed.
    func isDue(at now: Date) -> Bool {
        switch self {
        case .immediately:
            true
        case .after(let interval, let repeats):
            !repeats && interval <= .zero
        case .date(let date):
            date <= now
        case .calendar:
            false
        }
    }
}

extension DateComponents {
    /// Whether any component a calendar trigger matches on is set.
    var namesPartOfADate: Bool {
        let parts: [Int?] = [
            era, year, month, day, hour, minute, second, nanosecond, weekday, weekdayOrdinal, quarter, weekOfMonth,
            weekOfYear, yearForWeekOfYear
        ]
        return parts.contains { $0 != nil }
    }
}

extension Duration {
    /// The duration in seconds, as Foundation counts time.
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
