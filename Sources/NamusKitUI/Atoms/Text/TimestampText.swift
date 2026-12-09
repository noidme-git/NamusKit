import SwiftUI

/// When something happened, in the person's locale and calendar: "2 hr. ago", "4 Dec", "14:05".
///
/// A relative time stays current, updating once a minute; anything under a minute old reads "now", as does a time a
/// little in the future, as a clock that runs ahead can make, rather than "in 1 min.". A date leaves out the year
/// while it's this year, and updates only when a new year starts; a time of day never updates. VoiceOver always reads
/// the full date and time, such as "Friday, 4 December 2026 at 2:05 PM". The view only draws, and writes nothing to
/// the log.
///
/// ```swift
/// TimestampText(message.sentAt)                  // 2 hr. ago
/// TimestampText(order.deliveredAt, style: .date) // 4 Dec
/// ```
///
/// Don't use it for a time still to come that counts down: that's ``CountdownText``.
///
/// - Made of: `Text` formatting the date, in a text role.
/// - Used by: an app's rows, messages and orders.
public struct TimestampText: View {
    /// How a timestamp is written.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// How long ago, in short units: "now" for under a minute, then "5 min. ago", "2 hr. ago", "3 days ago".
        case relative
        /// The day and month, with the year when it isn't this year: "4 Dec", "4 Dec 2025".
        case date
        /// The time of day: "14:05", or "2:05 PM" where the locale uses a 12-hour clock.
        case time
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

    /// The timestamp.
    public var body: some View {
        switch style {
        case .relative:
            TimelineView(.everyMinute) { context in
                spoken(Text(context.date, format: TimestampFormat.relativeStyle(
                    for: date,
                    now: context.date,
                    calendar: calendar
                )))
            }
        case .date:
            TimelineView(NewYearSchedule(calendar: calendar, timeZone: timeZone)) { context in
                spoken(Text(date, format: TimestampFormat.dateStyle(
                    for: date,
                    now: context.date,
                    calendar: calendar,
                    timeZone: timeZone
                )))
            }
        case .time:
            spoken(Text(date, format: TimestampFormat.timeStyle(calendar: calendar, timeZone: timeZone)))
        }
    }

    /// `text`, which VoiceOver reads as the full date and time.
    private func spoken(_ text: Text) -> some View {
        text.viewAccessibility(TimestampFormat.accessibility(date: date, calendar: calendar, timeZone: timeZone))
    }
}

/// How the kit writes a timestamp: the one owner of the rules, for every view that shows one.
enum TimestampFormat {
    /// What VoiceOver hears of a timestamp, whatever its style: the whole date and time, in words.
    static func accessibility(date: Date, calendar: Calendar, timeZone: TimeZone) -> ViewAccessibility {
        ViewAccessibility(label: .text(Text(date, format: spokenStyle(calendar: calendar, timeZone: timeZone))))
    }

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

    /// `calendar`, counting days and years in `timeZone`.
    static func zoned(_ calendar: Calendar, in timeZone: TimeZone) -> Calendar {
        var zoned = calendar
        zoned.timeZone = timeZone
        return zoned
    }
}

/// When a date's text updates: now, then as each new year starts in the calendar's time zone, when a date from
/// the year that ended starts to show its year.
struct NewYearSchedule: TimelineSchedule {
    /// The calendar years are counted in, in the time zone the date is shown in.
    let calendar: Calendar

    /// The schedule of years in `calendar`, counted in `timeZone`.
    init(calendar: Calendar, timeZone: TimeZone) {
        self.calendar = TimestampFormat.zoned(calendar, in: timeZone)
    }

    /// The dates from `startDate`.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, calendar: calendar)
    }

    /// A start, then the start of each year after it.
    struct Entries: Sequence, IteratorProtocol {
        /// The date the next call returns.
        var upcoming: Date?
        /// The calendar years are counted in.
        let calendar: Calendar

        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            upcoming = calendar.dateInterval(of: .year, for: date)?.end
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
        }
        .textRole(.secondary)
    }
}
