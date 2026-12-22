import SwiftUI

extension CountdownText {
    /// How a countdown writes the time left.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// To the second, as a clock does: "2:14:09". The default.
        case clock
        /// In hours and minutes, in the system's words, updating each minute: "3 hrs, 20 min", as a cut-off reads.
        /// The minutes round up, so it never reads none while some time is left.
        case minutes
        /// In days, in the system's words, updating as each day starts where it's shown: "in 5 days", "tomorrow" or
        /// "today", as a window of days reads.
        case days
    }
}

extension CountdownText.Style {
    /// How often a countdown in the style updates before its end: each minute for the clock, whose words for
    /// VoiceOver are in minutes, and in minutes; as each day starts in `calendar`, in `timeZone`, in days.
    func step(calendar: Calendar, timeZone: TimeZone) -> CountdownSchedule.Step {
        switch self {
        case .clock, .minutes: .minute
        case .days: .day(CalendarBoundarySchedule(.day, calendar: calendar, timeZone: timeZone))
        }
    }
}

/// A countdown's time left in minutes or days at one moment: what it shows and what VoiceOver reads, the same time in
/// the system's short and full words. The one owner of those styles' words; the clock has none, since the system's
/// timer writes it.
struct CountdownWords: Equatable {
    /// What shows: "3 hrs, 20 min", "in 5 days".
    let shown: ViewAccessibility.Words
    /// What VoiceOver reads: "3 hours, 20 minutes", "in 5 days".
    let spoken: ViewAccessibility.Words

    /// The style the minutes show in: hours and minutes, in short words.
    static let minutesStyle = Duration.UnitsFormatStyle(
        allowedUnits: [.hours, .minutes],
        width: .abbreviated,
        maximumUnitCount: 2,
        fractionalPart: .hide(rounded: .down)
    )

    /// The style VoiceOver reads the minutes in: the same hours and minutes, in full words.
    static let spokenMinutesStyle = Duration.UnitsFormatStyle(
        allowedUnits: [.hours, .minutes],
        width: .wide,
        maximumUnitCount: 2,
        fractionalPart: .hide(rounded: .down)
    )

    /// The words of a countdown to `end` in `style` at `now`, counting days in `calendar`; nil for the clock.
    init?(_ style: CountdownText.Style, now: Date, end: Date, calendar: Calendar) {
        switch style {
        case .clock:
            return nil
        case .minutes:
            let left = Self.minutesLeft(now: now, end: end)
            shown = .formatted(left, format: Self.minutesStyle)
            spoken = .formatted(left, format: Self.spokenMinutesStyle)
        case .days:
            let days = ViewAccessibility.Words.formatted(now, format: Self.daysStyle(until: end, calendar: calendar))
            shown = days
            spoken = days
        }
    }

    /// The time left at `now` to `end` in whole minutes, rounded up: right until the next minutely update, whose steps
    /// are counted back from the end; none once it's ended.
    static func minutesLeft(now: Date, end: Date) -> Duration {
        let minutes = (end.timeIntervalSince(now) / 60).rounded(.up)
        return .seconds(Int64(max(minutes, 0)) * 60)
    }

    /// The style the days are written in: `end` against the moment it formats, in whole days the way `calendar`
    /// counts them, by name where the language has one: "today", "tomorrow", else "in 5 days".
    static func daysStyle(until end: Date, calendar: Calendar) -> Date.AnchoredRelativeFormatStyle {
        var style = Date.AnchoredRelativeFormatStyle(
            anchor: end,
            presentation: .named,
            unitsStyle: .wide,
            calendar: calendar
        )
        style.allowedFields = [.day]
        return style
    }
}

extension CountdownSpeech {
    /// What VoiceOver hears of a countdown in `style` at `now`, counting days in `calendar`: "Time left", then the time
    /// left as the style shows it, in full words, or the app's words once it's ended. The clock reads as
    /// ``accessibility(now:end:endedText:)`` says; days change only as a day starts, so they don't update often.
    static func accessibility(
        _ style: CountdownText.Style,
        now: Date,
        end: Date,
        endedText: Text,
        calendar: Calendar
    ) -> ViewAccessibility {
        guard value(now: now, end: end) != .ended,
              let words = CountdownWords(style, now: now, end: end, calendar: calendar)
        else {
            return accessibility(now: now, end: end, endedText: endedText)
        }
        return ViewAccessibility(
            label: .words(label),
            value: words.spoken,
            traits: style == .days ? [] : .updatesFrequently
        )
    }
}
