import SwiftUI

/// The line under a meter about when its allowance renews or ends, as
/// ``QuotaMeterLook/renewalLine(renewal:end:at:calendar:timeZone:)`` picks it at each moment: the day it renews,
/// "Renews on 5 Jan"; in its last week, the days left, "Renews in 5 days"; in its last day, "Renews in" and a
/// countdown to it; or the last day it's valid, "Valid till 5 Jan". It updates as each day starts, since the days left
/// then change and a new year's date shows or drops its year, as the clock takes over, and at the date itself.
struct QuotaMeterRenewal: View {
    /// When the allowance renews, as the app gives it.
    let renewalDate: Date?
    /// When the allowance ends without renewing, as the app gives it.
    let endDate: Date?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        // The line is about the earlier of the two; it changes from the days to the clock a day before it.
        if let date = [renewalDate, endDate].compactMap(\.self).min() {
            let days = CalendarBoundarySchedule(.day, calendar: calendar, timeZone: timeZone)
            let schedule = CountdownSchedule(end: date, step: .day(days), warning: QuotaMeterLook.clockWithin)
            TimelineView(schedule) { context in
                if let line = QuotaMeterLook.renewalLine(
                    renewal: renewalDate,
                    end: endDate,
                    at: context.date,
                    calendar: calendar,
                    timeZone: timeZone
                ) {
                    lineView(line, now: context.date)
                }
            }
        }
    }

    /// `line`, as it shows at `now`.
    @ViewBuilder
    private func lineView(_ line: QuotaMeterLook.RenewalLine, now: Date) -> some View {
        let accessibility = QuotaMeterLook.renewalAccessibility(
            line,
            calendar: calendar,
            timeZone: timeZone,
            locale: locale
        )
        let words = QuotaMeterLook.shownWords(line, now: now, calendar: calendar, timeZone: timeZone, locale: locale)
        if let words {
            Text(words)
                .textRole(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .viewAccessibility(accessibility)
        } else if case .renewsIn(let date) = line {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                Text(QuotaMeterLook.renewsInWords)
                    .textRole(.footnote)
                    .viewAccessibility(.hidden)
                CountdownText(until: date, endedText: Text(QuotaMeterLook.renewingWords), warningBelow: .zero)
                    .viewAccessibility(accessibility)
            }
        }
    }
}

extension QuotaMeterLook {
    /// What the line under a meter says about its renewal or its end.
    enum RenewalLine: Hashable {
        /// The day it renews, "Renews on 5 Jan": more than ``daysWithin`` days away.
        case renewsOn(Date)
        /// How many days are left until it renews, as the calendar counts them, "Renews in 5 days": in its last
        /// ``daysWithin`` days, until the last ``clockWithin``.
        case renewsInDays(Int)
        /// A countdown to the renewal, "Renews in 3:59:12": in its last day, then "Renewing" once it's due.
        case renewsIn(Date)
        /// The last day it's valid, "Valid till 5 Jan": it ends without renewing, or before it would. After the end it
        /// still says the app's date: the kit never makes up a state.
        case validTill(Date)
    }

    /// How near the renewal the line turns from its days to a countdown: a day, in seconds.
    static let clockWithin: TimeInterval = 86_400

    /// How near the renewal, in days as the calendar counts them, the line turns from its day to the days left: a week.
    static let daysWithin = 7

    /// The line under a meter at `now`, for an allowance that renews at `renewal` or ends at `end`: the renewal, where
    /// it comes first, as its day while it's more than ``daysWithin`` days away, counted in `calendar` in `timeZone`,
    /// then as the days left, and as a countdown in its last ``clockWithin``; the end, where it comes first or at the
    /// same moment, or alone; nil with neither.
    static func renewalLine(
        renewal: Date?,
        end: Date?,
        at now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> RenewalLine? {
        if let renewal, end.map({ renewal < $0 }) ?? true {
            guard renewal.timeIntervalSince(now) > clockWithin else { return .renewsIn(renewal) }
            let zoned = TimestampFormat.zoned(calendar, in: timeZone)
            let days = zoned.dateComponents(
                [.day],
                from: zoned.startOfDay(for: now),
                to: zoned.startOfDay(for: renewal)
            ).day ?? .max
            return days > daysWithin ? .renewsOn(renewal) : .renewsInDays(max(days, 1))
        }
        return end.map(RenewalLine.validTill)
    }

    /// The words `line` shows at `now`, its day written as the kit writes a date, with the year only where it isn't
    /// `now`'s, in `calendar`, `timeZone` and `locale`; nil for the countdown, which draws its own.
    static func shownWords(
        _ line: RenewalLine,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone,
        locale: Locale
    ) -> LocalizedStringResource? {
        func style(for date: Date) -> Date.FormatStyle {
            TimestampFormat.dateStyle(for: date, now: now, calendar: calendar, timeZone: timeZone).locale(locale)
        }
        return switch line {
        case .renewsOn(let date): renewsOnWords(date, style: style(for: date))
        case .renewsInDays(let days): renewsInDaysWords(days)
        case .validTill(let date): KitWords.validTill(date, style: style(for: date))
        case .renewsIn: nil
        }
    }

    /// What VoiceOver hears of `line`: one element for a day, read in full with its weekday and year, so it never
    /// depends on when it's read, "Renews on Tuesday, 5 January 2027" or "Valid till Tuesday, 5 January 2027"; the
    /// days left as they show, "Renews in 5 days"; for the countdown, "Renews in", in place of its own "Time left",
    /// with the time left as its value.
    static func renewalAccessibility(
        _ line: RenewalLine,
        calendar: Calendar,
        timeZone: TimeZone,
        locale: Locale
    ) -> ViewAccessibility {
        let spoken = TimestampFormat.spokenDayStyle(calendar: calendar, timeZone: timeZone).locale(locale)
        return switch line {
        case .renewsOn(let date): .reading(.kit(renewsOnWords(date, style: spoken)))
        case .renewsInDays(let days): .reading(.kit(renewsInDaysWords(days)))
        case .validTill(let date): .reading(.kit(KitWords.validTill(date, style: spoken)))
        case .renewsIn: ViewAccessibility(label: .words(.kit(renewsInWords)))
        }
    }

    /// "Renews on 5 Jan": the day an allowance renews, as the app gives it, written in `style`.
    static func renewsOnWords(_ date: Date, style: Date.FormatStyle) -> LocalizedStringResource {
        LocalizedStringResource(
            "Renews on \(date, format: style)",
            bundle: #bundle,
            comment: """
                Under an allowance, such as 3 of 5 left: the day it renews, as the app gives it, such as Renews on \
                5 Jan; VoiceOver reads the day in full, Renews on Tuesday, 5 January 2027.
                """
        )
    }

    /// "Renews in 5 days": how many days are left, as the calendar counts them, until an allowance renews, in its
    /// last week; in the form the language gives that number.
    static func renewsInDaysWords(_ days: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "Renews in \(days) days",
            bundle: #bundle,
            comment: """
                Under an allowance in its last week: the days until it renews; the date shows before that, a clock \
                in its last day.
                """
        )
    }

    /// "Renews in".
    static var renewsInWords: LocalizedStringResource {
        LocalizedStringResource(
            "Renews in",
            bundle: #bundle,
            comment: """
                Before a countdown under an allowance such as likes, and VoiceOver's name for that countdown: the time \
                left until the allowance renews, such as Renews in 3:59:12.
                """
        )
    }

    /// "Renewing": what the countdown shows once its time has run out, until the app gives the renewed allowance.
    static var renewingWords: LocalizedStringResource {
        LocalizedStringResource(
            "Renewing",
            bundle: #bundle,
            comment: """
                Shown in place of the countdown under an allowance such as likes once its time has run out, while the \
                app renews it.
                """
        )
    }
}
