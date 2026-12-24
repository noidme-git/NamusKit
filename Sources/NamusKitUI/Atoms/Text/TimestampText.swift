import SwiftUI

/// When something happened, in the person's locale and calendar: "2 hr. ago", "4 Dec", "14:05", "Yesterday",
/// "last seen today at 14:05".
///
/// A relative time stays current, updating once a minute; anything under a minute old reads "now", as does any time
/// in the future, as a clock that runs ahead can make, rather than "in 1 min.". A date leaves out the year
/// while it's this year, and updates only when a new year starts; a time of day never updates. The styles that name
/// days (``Style/compact``, ``Style/day`` and ``Style/lastSeen``) update as each day starts where they're shown, so
/// "Today" turns "Yesterday" at midnight.
///
/// VoiceOver reads the full date and time, such as "Friday, 4 December 2026 at 2:05 PM"; a day's date without the
/// time; and a last-seen line as it's written.
///
/// ```swift
/// TimestampText(message.sentAt)                       // 2 hr. ago
/// TimestampText(order.deliveredAt, style: .date)      // 4 Dec
/// TimestampText(thread.lastDate, style: .compact)     // 14:05, Yesterday, Monday, 04/12/2026
/// TimestampText(day, style: .day)                     // Today, Yesterday, Monday, 4 December 2026
/// TimestampText(contact.lastSeen, style: .lastSeen)   // last seen today at 14:05
/// ```
///
/// Don't show a last-seen time the person chose to hide: the app decides whether to show one. Don't use it for a
/// time still to come that counts down: that's ``CountdownText``. The view only draws, and writes nothing to the log.
///
/// - Made of: `Text` formatting the date, in a text role.
/// - Used by: ``CallRow``, ``InlineNotice``, ``MediaViewer``, ``NotificationRow``, ``PersonTitle``, ``ProfileCard``,
///   ``BidHistoryList``, ``OrderRow``, ``StoryViewer``,
///   ``ProfileTile``, ``QuestionAnswerRow``, ``ReceiptRow``, ``RequestRow``, ``ReviewRow``, ``StatusTimeline``,
///   ``ThreadRow``, ``TimestampLine``, and an app's rows, messages, orders and people.
public struct TimestampText: View {
    /// How a timestamp is written.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// How long ago, in short units: "now" for under a minute, then "5 min. ago", "2 hr. ago", "3 days ago".
        case relative
        /// The day and month, with the year when it isn't this year: "4 Dec", "4 Dec 2025".
        case date
        /// The time of day: "14:05", or "2:05 PM" where the locale uses a 12-hour clock.
        case time
        /// As short as a list row needs: the time today, "Yesterday", the weekday within the last week, else a short
        /// date: "14:05", "Yesterday", "Monday", "04/12/2026".
        case compact
        /// The day, for a notice between the days of a conversation: "Today", "Yesterday", the weekday within the
        /// last week, else the full date: "Monday", "4 December 2026".
        case day
        /// When someone was last around, as a line under their name: "last seen today at 14:05", "last seen
        /// yesterday at 14:05", "last seen Monday at 14:05", "last seen 4 Dec".
        case lastSeen
    }

    private let date: Date
    private let style: Style

    /// Creates the text of a timestamp.
    ///
    /// - Parameters:
    ///   - date: When it happened.
    ///   - style: How it's written; relative by default.
    public init(_ date: Date, style: Style = .relative) {
        self.date = date
        self.style = style
    }

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    /// The timestamp.
    public var body: some View {
        TimelineView(CalendarBoundarySchedule(style.updateUnit, calendar: calendar, timeZone: timeZone)) { context in
            let moment = TimestampMoment(
                date: date,
                now: context.date,
                calendar: calendar,
                timeZone: timeZone,
                locale: locale
            )
            TimestampFormat.words(style, at: moment)
                .text(in: locale)
                .viewAccessibility(TimestampFormat.accessibility(style, at: moment))
        }
    }
}

extension TimestampText.Style {
    /// The unit of time whose starts change what the style writes, so the text updates at them: each minute for a
    /// relative time, each day for the styles that name days, each year for a date; nil for a time of day, which
    /// never changes.
    var updateUnit: Calendar.Component? {
        switch self {
        case .relative: .minute
        case .date: .year
        case .time: nil
        case .compact, .day, .lastSeen: .day
        }
    }
}

/// How the kit writes a timestamp: the one owner of the rules, for every view that shows one.
enum TimestampFormat {
    /// How old a date can be and still read "now": a minute, the least a relative time updates by.
    static let nowInterval: TimeInterval = 60

    /// The style that writes how long before `now` a date was, formatting `now`: "2 hr. ago". A date less than
    /// ``nowInterval`` before `now`, or after it, reads "now".
    ///
    /// A minutely update gives the start of the minute as `now`, so a seconds count would be wrong by up to a minute
    /// and stay that way until the next update; under a minute reads "now" instead.
    static func relativeStyle(for date: Date, now: Date, calendar: Calendar) -> Date.AnchoredRelativeFormatStyle {
        Date.AnchoredRelativeFormatStyle(
            anchor: now.timeIntervalSince(date) < nowInterval ? now : date,
            presentation: .named,
            unitsStyle: .abbreviated,
            calendar: calendar
        )
    }

    /// The style a date is written in: day and month, and the year when it isn't `now`'s year.
    static func dateStyle(for date: Date, now: Date, calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        let zoned = zoned(calendar, in: timeZone)
        let style = Date.FormatStyle(calendar: zoned, timeZone: timeZone).day().month(.abbreviated)
        let isThisYear = zoned.isDate(date, equalTo: now, toGranularity: .year)
        return isThisYear ? style : style.year()
    }

    /// The style a time of day is written in: hours and minutes, on the locale's clock.
    static func timeStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: timeZone)
    }

    /// The style VoiceOver reads every timestamp in: the weekday, the full date and the time.
    static func spokenStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: timeZone)
            .weekday(.wide).day().month(.wide).year().hour().minute()
    }

    /// The style VoiceOver reads a day in: the weekday and the full date, without a time.
    static func spokenDayStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: timeZone).weekday(.wide).day().month(.wide).year()
    }

    /// The style a weekday is written in: "Monday".
    static func weekdayStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: timeZone).weekday(.wide)
    }

    /// The style a list row's older date is written in: the locale's short numeric date, "04/12/2026".
    static func numericDateStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(date: .numeric, time: .omitted, calendar: calendar, timeZone: timeZone)
    }

    /// The style a day notice's older date is written in: the full date, "4 December 2026".
    static func longDateStyle(calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(date: .long, time: .omitted, calendar: calendar, timeZone: timeZone)
    }

    /// `calendar`, counting days and years in `timeZone`.
    static func zoned(_ calendar: Calendar, in timeZone: TimeZone) -> Calendar {
        var zoned = calendar
        zoned.timeZone = timeZone
        return zoned
    }

    /// What `style` writes at `moment`: one owner for every style's words, shown and, for a last-seen line, spoken.
    static func words(_ style: TimestampText.Style, at moment: TimestampMoment) -> ViewAccessibility.Words {
        let (date, now, calendar, timeZone, locale) = (
            moment.date, moment.now, moment.calendar, moment.timeZone, moment.locale
        )
        switch (style, moment.day) {
        case (.relative, _):
            return .formatted(now, format: relativeStyle(for: date, now: now, calendar: calendar).locale(locale))
        case (.date, _):
            let style = dateStyle(for: date, now: now, calendar: calendar, timeZone: timeZone)
            return .formatted(date, format: style.locale(locale))
        case (.time, _), (.compact, .today):
            return .formatted(date, format: timeStyle(calendar: calendar, timeZone: timeZone).locale(locale))
        case (.compact, .yesterday), (.day, .yesterday):
            return .kit(yesterday(locale: locale))
        case (.compact, .thisWeek), (.day, .thisWeek):
            return .formatted(date, format: weekdayStyle(calendar: calendar, timeZone: timeZone).locale(locale))
        case (.compact, .earlier):
            return .formatted(date, format: numericDateStyle(calendar: calendar, timeZone: timeZone).locale(locale))
        case (.day, .today):
            return .kit(today(locale: locale))
        case (.day, .earlier):
            return .formatted(date, format: longDateStyle(calendar: calendar, timeZone: timeZone).locale(locale))
        case (.lastSeen, _):
            return .kit(lastSeen(at: moment))
        }
    }

    /// What VoiceOver reads for `style` at `moment`: the full date and time; a day's date without the time; a
    /// last-seen line as it's written.
    static func accessibility(_ style: TimestampText.Style, at moment: TimestampMoment) -> ViewAccessibility {
        let (date, calendar, timeZone) = (moment.date, moment.calendar, moment.timeZone)
        return switch style {
        case .relative, .date, .time, .compact:
            .reading(.formatted(date, format: spokenStyle(calendar: calendar, timeZone: timeZone)))
        case .day:
            .reading(.formatted(date, format: spokenDayStyle(calendar: calendar, timeZone: timeZone)))
        case .lastSeen:
            .reading(words(style, at: moment))
        }
    }

    /// "Today", in `locale`.
    private static func today(locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource(
            "Today",
            locale: locale,
            bundle: #bundle,
            comment: "A day notice in a conversation, or a list row's date, for something from today."
        )
    }

    /// "Yesterday", in `locale`.
    private static func yesterday(locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource(
            "Yesterday",
            locale: locale,
            bundle: #bundle,
            comment: "A day notice in a conversation, or a list row's date, for something from yesterday."
        )
    }

    /// "last seen today at 14:05" and the like: when someone was last around, by the day it was.
    private static func lastSeen(at moment: TimestampMoment) -> LocalizedStringResource {
        let (date, locale) = (moment.date, moment.locale)
        let time = timeStyle(calendar: moment.calendar, timeZone: moment.timeZone).locale(locale)
        switch moment.day {
        case .today:
            return LocalizedStringResource(
                "last seen today at \(date, format: time)",
                locale: locale,
                bundle: #bundle,
                comment: """
                    A line under a person's name: when they were last around, today. The time is already \
                    written as the language writes one, such as 14:05.
                    """
            )
        case .yesterday:
            return LocalizedStringResource(
                "last seen yesterday at \(date, format: time)",
                locale: locale,
                bundle: #bundle,
                comment: """
                    A line under a person's name: when they were last around, yesterday. The time is already \
                    written as the language writes one, such as 14:05.
                    """
            )
        case .thisWeek:
            let weekday = weekdayStyle(calendar: moment.calendar, timeZone: moment.timeZone).locale(locale)
            return LocalizedStringResource(
                "last seen \(date, format: weekday) at \(date, format: time)",
                locale: locale,
                bundle: #bundle,
                comment: """
                    A line under a person's name: when they were last around, within the last week. The first \
                    value is the weekday, such as Monday; the second the time, such as 14:05.
                    """
            )
        case .earlier:
            let shown = dateStyle(for: date, now: moment.now, calendar: moment.calendar, timeZone: moment.timeZone)
                .locale(locale)
            return LocalizedStringResource(
                "last seen \(date, format: shown)",
                locale: locale,
                bundle: #bundle,
                comment: """
                    A line under a person's name: when they were last around, more than a week ago. The date \
                    is already written as the language writes one, such as 4 Dec.
                    """
            )
        }
    }
}

/// A timestamp at one moment: the date it shows, now, and the calendar, time zone and locale it's written in.
struct TimestampMoment {
    /// When it happened.
    let date: Date
    /// The moment it's shown at.
    let now: Date
    /// The calendar days and years are counted in.
    let calendar: Calendar
    /// The time zone it's shown in.
    let timeZone: TimeZone
    /// The locale it's written in.
    let locale: Locale

    /// The day `date` falls on, seen from `now`.
    var day: TimestampDay {
        TimestampDay(date, now: now, calendar: calendar, timeZone: timeZone)
    }
}

/// Which day a date falls on, as the styles that name days count them, in the time zone it's shown in.
enum TimestampDay: Hashable, CaseIterable {
    /// The same day as now, at any time of it, a little ahead included.
    case today
    /// The day before today.
    case yesterday
    /// One of the five days before yesterday: within the last week, where a weekday names it without doubt.
    case thisWeek
    /// Before that, or a day after today, as a clock far ahead can make.
    case earlier

    /// How many days before today still count as this week: the five before yesterday.
    static let weekLength = 6

    /// The day `date` falls on, seen at `now` in `calendar`, counted in `timeZone`.
    init(_ date: Date, now: Date, calendar: Calendar, timeZone: TimeZone) {
        let zoned = TimestampFormat.zoned(calendar, in: timeZone)
        let days = zoned.dateComponents([.day], from: zoned.startOfDay(for: date), to: zoned.startOfDay(for: now)).day
        switch days ?? Int.min {
        case 0: self = .today
        case 1: self = .yesterday
        case 2...Self.weekLength: self = .thisWeek
        default: self = .earlier
        }
    }
}

/// When a timestamp's text updates: now, then as each new minute, day or year starts in the calendar's time zone,
/// whichever changes how its date is written; or only now, for a time of day. A countdown in days updates on its days.
package struct CalendarBoundarySchedule: TimelineSchedule {
    /// The unit whose starts the text updates at; nil for none after the first.
    let component: Calendar.Component?
    /// The calendar the units are counted in, in the time zone the date is shown in.
    let calendar: Calendar

    /// The schedule of `component`'s starts in `calendar`, counted in `timeZone`; with no component, only the start.
    init(_ component: Calendar.Component?, calendar: Calendar, timeZone: TimeZone) {
        self.component = component
        self.calendar = TimestampFormat.zoned(calendar, in: timeZone)
    }

    /// The dates from `startDate`.
    package func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, schedule: self)
    }

    /// The start of the unit after the one `date` falls in, such as the next midnight; nil with no unit.
    func start(after date: Date) -> Date? {
        component.flatMap { calendar.dateInterval(of: $0, for: date)?.end }
    }

    /// A start, then the start of each unit after it.
    package struct Entries: Sequence, IteratorProtocol {
        /// The date the next call returns.
        var upcoming: Date?
        /// The schedule the dates follow.
        let schedule: CalendarBoundarySchedule

        package mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = schedule.start(after: date)
            return date
        }
    }
}

#Preview {
    @Previewable @State var now = Date.now
    ThemesPreview {
        VStack(alignment: .leading) {
            TimestampText(now.addingTimeInterval(-2 * 60 * 60))
            TimestampText(now.addingTimeInterval(-5 * 24 * 60 * 60), style: .date)
            TimestampText(now.addingTimeInterval(-400 * 24 * 60 * 60), style: .date)
            TimestampText(now, style: .time)
            TimestampText(now.addingTimeInterval(-26 * 60 * 60), style: .compact)
            TimestampText(now.addingTimeInterval(-3 * 24 * 60 * 60), style: .day)
            TimestampText(now.addingTimeInterval(-15 * 60), style: .lastSeen)
        }
        .textRole(.secondary)
    }
}
