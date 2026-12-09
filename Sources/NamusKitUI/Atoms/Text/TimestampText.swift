import SwiftUI

/// When something happened, in the person's locale and calendar: "2 hr. ago", "4 Dec", "14:05".
///
/// A relative time stays current, updating once a minute, and a time a little in the future, as a clock that runs
/// ahead can make, reads "now" rather than "in 1 min.". A date leaves out the year while it's this year. VoiceOver
/// always reads the full date and time, such as "Friday, 4 December 2026 at 2:05 PM". The view only draws, and
/// writes nothing to the log.
///
/// ```swift
/// TimestampText(message.sentAt)                  // 2 hr. ago
/// TimestampText(order.deliveredAt, style: .date) // 4 Dec
/// ```
public struct TimestampText: View {
    /// How a timestamp is written.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// How long ago, in short units: "now", "5 min. ago", "2 hr. ago", "3 days ago".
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
        TimelineView(.everyMinute) { context in
            TimestampFormat.shown(date, style: style, now: context.date, calendar: calendar, timeZone: timeZone)
                .accessibilityLabel(
                    Text(date, format: TimestampFormat.spokenStyle(calendar: calendar, timeZone: timeZone))
                )
        }
    }
}

/// How the kit writes a timestamp: the one owner of the rules, for every view that shows one.
enum TimestampFormat {
    /// The timestamp `date` as it's shown at `now`.
    static func shown(_ date: Date, style: TimestampText.Style, now: Date, calendar: Calendar, timeZone: TimeZone)
        -> Text {
        switch style {
        case .relative:
            Text(now, format: relativeStyle(for: date, now: now, calendar: calendar))
        case .date:
            Text(date, format: dateStyle(for: date, now: now, calendar: calendar, timeZone: timeZone))
        case .time:
            Text(date, format: timeStyle(calendar: calendar, timeZone: timeZone))
        }
    }

    /// The style that writes how long before `now` a date was, formatting `now`: "2 hr. ago". A date after `now`
    /// counts as now.
    static func relativeStyle(for date: Date, now: Date, calendar: Calendar) -> Date.AnchoredRelativeFormatStyle {
        Date.AnchoredRelativeFormatStyle(
            anchor: min(date, now),
            presentation: .named,
            unitsStyle: .abbreviated,
            calendar: calendar
        )
    }

    /// The style a date is written in: day and month, and the year when it isn't `now`'s year.
    static func dateStyle(for date: Date, now: Date, calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        var zoned = calendar
        zoned.timeZone = timeZone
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
}

#Preview {
    @Previewable @State var now = Date.now
    EveryThemePreview {
        VStack(alignment: .leading) {
            TimestampText(now.addingTimeInterval(-2 * 60 * 60))
            TimestampText(now.addingTimeInterval(-5 * 24 * 60 * 60), style: .date)
            TimestampText(now.addingTimeInterval(-400 * 24 * 60 * 60), style: .date)
            TimestampText(now, style: .time)
        }
        .textRole(.secondary)
    }
}
