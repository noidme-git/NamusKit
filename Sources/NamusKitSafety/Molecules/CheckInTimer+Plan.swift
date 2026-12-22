import Foundation
import NamusKitCore

extension CheckInTimer {
    /// When check-ins fall due, and how long a missed one waits before the recipients are told.
    ///
    /// ```swift
    /// // Walking home: check in within 30 minutes, or the family hears after 10 more.
    /// let walk = CheckInTimer.Plan(schedule: .once(after: .seconds(30 * 60)), gracePeriod: .seconds(10 * 60))
    ///
    /// // Every morning by 9:30, with half an hour's grace.
    /// let mornings = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9, minute: 30)),
    ///                                  gracePeriod: .seconds(30 * 60))
    /// ```
    public struct Plan: Sendable, Hashable, Codable {
        /// When check-ins fall due.
        public var schedule: Schedule
        /// How long after a check-in falls due the person can still check in before the recipients are told.
        public var gracePeriod: Duration
        /// For a ``Schedule/calendar(matching:)`` schedule, how long before a check-in falls due a check-in counts for
        /// it. An earlier one counts for nothing, so a check-in the evening before doesn't answer the morning's.
        public var earlyCheckInWindow: Duration

        /// Creates a plan.
        ///
        /// - Parameters:
        ///   - schedule: When check-ins fall due.
        ///   - gracePeriod: How long a missed check-in waits before the recipients are told; 15 minutes by default.
        ///   - earlyCheckInWindow: For a calendar schedule, how long before a check-in falls due a check-in counts for
        ///     it; an hour by default.
        public init(
            schedule: Schedule,
            gracePeriod: Duration = .seconds(15 * 60),
            earlyCheckInWindow: Duration = .seconds(60 * 60)
        ) {
            self.schedule = schedule
            self.gracePeriod = gracePeriod
            self.earlyCheckInWindow = earlyCheckInWindow
        }
    }

    /// When check-ins fall due.
    public enum Schedule: Sendable, Hashable, Codable {
        /// One check-in, due `after` the timer starts, such as for a walk home. Checking in, early or late, ends it.
        case once(after: Duration)
        /// A check-in due every `interval`, counted from the start and then from each check-in, so checking in
        /// early puts the next one off.
        case every(Duration)
        /// A check-in due whenever the date and time match `components` in the timer's calendar, such as every day at
        /// 9:30, as an alarm clock goes: in the calendar's time zone, which by default follows the device's, and on a
        /// day the time doesn't exist, as when the clocks go forward, at the next time that does.
        case calendar(matching: DateComponents)
    }
}

extension CheckInTimer.Plan {
    /// Checks that the plan can run: its times aren't negative, an interval is positive, and a calendar schedule names
    /// a date that comes.
    ///
    /// - Throws: ``SafetyError/invalidDuration`` or ``SafetyError/invalidSchedule``.
    func validate(startingAt start: Date, in calendar: Calendar) throws(SafetyError) {
        guard gracePeriod >= .zero, earlyCheckInWindow >= .zero else { throw .invalidDuration }
        switch schedule {
        case .once(let after):
            guard after >= .zero else { throw .invalidDuration }
        case .every(let interval):
            guard interval > .zero else { throw .invalidDuration }
        case .calendar:
            guard firstDue(startingAt: start, in: calendar) != nil else { throw .invalidSchedule }
        }
    }

    /// When the first check-in falls due, for a timer started at `start`; nil when a calendar schedule names no date to
    /// come.
    func firstDue(startingAt start: Date, in calendar: Calendar) -> Date? {
        switch schedule {
        case .once(let after), .every(let after):
            start.addingTimeInterval(after.timeInterval)
        case .calendar(let components):
            components.namesPartOfADate ? calendar.nextDate(after: start, matching: components) : nil
        }
    }

    /// When the check-in after the one due at `due` falls due, the person having checked in at `date`; nil when the
    /// plan is over.
    func nextDue(afterCheckInAt date: Date, answering due: Date, in calendar: Calendar) -> Date? {
        switch schedule {
        case .once:
            nil
        case .every(let interval):
            date.addingTimeInterval(interval.timeInterval)
        case .calendar(let components):
            calendar.nextDate(after: max(due, date), matching: components)
        }
    }

    /// Whether a check-in at `date`, before the one due at `due`, counts for it.
    func countsEarlyCheckIn(at date: Date, for due: Date) -> Bool {
        switch schedule {
        case .once, .every: true
        case .calendar: due.timeIntervalSince(date) <= earlyCheckInWindow.timeInterval
        }
    }

    /// The plan, for logs: its kind and its grace period, never a time that tells when the person checks in, which a
    /// one-off wait or an interval would, read with the entry's date.
    var logDescription: String {
        let schedule = switch schedule {
        case .once: "once"
        case .every: "repeating"
        case .calendar: "on a calendar"
        }
        return "\(schedule), grace \(gracePeriod)"
    }
}

extension Calendar {
    /// The first date after `date` that matches `components`, as an alarm clock finds it: on a day the time doesn't
    /// exist, such as when the clocks go forward, the next time that does.
    func nextDate(after date: Date, matching components: DateComponents) -> Date? {
        nextDate(
            after: date,
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}

extension DateComponents {
    /// Whether any component a calendar schedule matches on is set.
    var namesPartOfADate: Bool {
        let parts: [Int?] = [
            era, year, month, day, hour, minute, second, nanosecond, weekday, weekdayOrdinal, quarter, weekOfMonth,
            weekOfYear, yearForWeekOfYear
        ]
        return parts.contains { $0 != nil }
    }
}
