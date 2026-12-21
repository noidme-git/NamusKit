import Foundation

/// Writes the day or days something arrives on, in the reader's calendar, to go in a sentence of the app's: "today"
/// or "tomorrow", the weekday's name for the five days after that, and a date from then on, "Tue, 24 Dec"; a range
/// shows its first and last day, "24 – 26 Dec".
///
/// A day is counted by the calendar, not by hours, so an arrival at half past midnight is "tomorrow" at half past
/// eleven. Every word is the system's, from its date formats in the reader's locale; the kit brings none. A range
/// within one day is that day, and a range over a year's end shows both years. The style writes the days as they are
/// when it formats them: in a view, ``ArrivalText`` writes them again at each midnight.
///
/// ```swift
/// Text("Arrives \(range, format: .arrival)")         // Arrives tomorrow
///
/// let leading = ArrivalFormatStyle(capitalizationContext: .beginningOfSentence)
/// Text("\(range, format: leading) at the latest")    // Tomorrow at the latest
/// ```
///
/// Where dates are compared side by side, give `namesDays: false`, and every day is its date with its weekday: "Thu,
/// 24 Dec", "Thu, 24 – Sat, 26 Dec".
public struct ArrivalFormatStyle: FormatStyle, Sendable {
    /// Whether a day in the coming week is named, "today", "tomorrow" or its weekday, rather than written as a date.
    public var namesDays: Bool
    /// The locale whose words and date order are used.
    public var locale: Locale
    /// The calendar days are counted in.
    public var calendar: Calendar
    /// The time zone whose midnights start the days.
    public var timeZone: TimeZone
    /// Where the days stand in the sentence around them, which sets whether a named day starts with a capital:
    /// `.beginningOfSentence` where the app's sentence starts with them, "Tomorrow"; `.unknown` leaves it as the
    /// locale writes it inside a sentence, "tomorrow".
    public var capitalizationContext: FormatStyleCapitalizationContext

    /// The moment the days are counted from; nil for the moment of formatting.
    var now: Date?
    /// Whether it writes what VoiceOver reads: every name in full.
    var isSpoken = false

    /// Creates the style.
    ///
    /// - Parameters:
    ///   - namesDays: Whether days near now are named; true by default.
    ///   - locale: The locale whose words and date order are used; the person's by default. SwiftUI gives a `Text`'s
    ///     format the environment's.
    ///   - calendar: The calendar days are counted in; the person's by default.
    ///   - timeZone: The time zone whose midnights start the days; the person's by default.
    ///   - capitalizationContext: Where the days stand in the app's sentence; `.unknown`, the default, for inside one.
    public init(
        namesDays: Bool = true,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        capitalizationContext: FormatStyleCapitalizationContext = .unknown
    ) {
        self.namesDays = namesDays
        self.locale = locale
        self.calendar = calendar
        self.timeZone = timeZone
        self.capitalizationContext = capitalizationContext
    }

    /// Creates the style, counting days from `now`, with its words placed for `capitalizationContext`.
    init(
        namesDays: Bool,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar,
        timeZone: TimeZone,
        now: Date?,
        capitalizationContext: FormatStyleCapitalizationContext
    ) {
        self.init(
            namesDays: namesDays,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone,
            capitalizationContext: capitalizationContext
        )
        self.now = now
    }

    /// The days of `arrival`: one day, or its first and last.
    public func format(_ arrival: ClosedRange<Date>) -> String {
        var counting = calendar
        counting.timeZone = timeZone
        let first = counting.startOfDay(for: arrival.lowerBound)
        guard counting.isDate(first, inSameDayAs: arrival.upperBound) else {
            return range(arrival.lowerBound..<arrival.upperBound, in: counting)
        }
        let today = counting.startOfDay(for: now ?? Date())
        let days = counting.dateComponents([.day], from: today, to: first).day
        switch days {
        case .some(0...1) where namesDays:
            return named(first, from: today, in: counting)
        case .some(2...6) where namesDays:
            return dateStyle(in: counting).weekday(.wide).format(first)
        default:
            return date(first, in: counting)
        }
    }

    /// The style in `locale`, as SwiftUI gives a `Text`'s format the environment's.
    public func locale(_ locale: Locale) -> ArrivalFormatStyle {
        var style = self
        style.locale = locale
        return style
    }

    /// The same style, writing what VoiceOver reads: every name in full, "Saturday, 26 December".
    var spoken: ArrivalFormatStyle {
        var style = self
        style.isSpoken = true
        return style
    }

    /// "today" or "tomorrow", in the system's words for `day` seen from `today`.
    private func named(_ day: Date, from today: Date, in calendar: Calendar) -> String {
        var style = Date.AnchoredRelativeFormatStyle(
            anchor: day,
            allowedFields: [.day],
            presentation: .named,
            unitsStyle: .wide,
            locale: locale,
            calendar: calendar
        )
        style.capitalizationContext = capitalizationContext
        return style.format(today)
    }

    /// A day as its date: "Tue, 24 Dec", or "Tuesday, 24 December" read aloud.
    private func date(_ day: Date, in calendar: Calendar) -> String {
        let weekday: Date.FormatStyle.Symbol.Weekday = isSpoken ? .wide : .abbreviated
        let month: Date.FormatStyle.Symbol.Month = isSpoken ? .wide : .abbreviated
        return dateStyle(in: calendar).weekday(weekday).day().month(month).format(day)
    }

    /// The first and last day of a range: "24 – 26 Dec", or with weekdays where days aren't named, "Thu, 24 – Sat, 26
    /// Dec"; with the year where they're in different years.
    private func range(_ range: Range<Date>, in calendar: Calendar) -> String {
        let month: Date.FormatStyle.Symbol.Month = isSpoken ? .wide : .abbreviated
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).day().month(month)
        guard !namesDays else { return style.format(range) }
        return style.weekday(isSpoken ? .wide : .abbreviated).format(range)
    }

    /// The style a day's own words are written in, in this style's locale, calendar and time zone.
    private func dateStyle(in calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(
            locale: locale,
            calendar: calendar,
            timeZone: timeZone,
            capitalizationContext: capitalizationContext
        )
    }
}

extension FormatStyle where Self == ArrivalFormatStyle {
    /// When something arrives, with days near now named, in the reader's locale, calendar and time zone: "tomorrow",
    /// "Monday", "Tue, 24 Dec", "24 – 26 Dec".
    public static var arrival: ArrivalFormatStyle {
        ArrivalFormatStyle()
    }
}
