import NamusKitCore
import SwiftUI

/// How a delivery promise line looks and reads at one moment: pure value code, which writes nothing to the log.
enum DeliveryPromiseLineLook {
    /// What a line shows, as its log says: how many options, and whether a cut-off shows with them.
    struct Shown: Equatable {
        /// How many options the line shows: one, or two with an alternative.
        let options: Int
        /// Whether a cut-off's line shows with any of them.
        let hasCutoff: Bool

        /// What a line of `options` in `style` shows at `now`, with the app's words for a cut-off where `hasTitle`.
        init(_ options: [DeliveryEstimate], style: DeliveryPromiseLine.Style, hasTitle: Bool, now: Date) {
            self.options = options.count
            hasCutoff = options.contains { option in
                DeliveryPromiseLineLook.cutoff(of: option, style: style, hasTitle: hasTitle, now: now) != nil
            }
        }
    }

    /// A moment a line is read at, and where: the time, and the calendar, time zone and locale it's read in.
    struct Moment {
        /// The time.
        let now: Date
        /// The calendar the days are counted in.
        let calendar: Calendar
        /// The time zone the days are counted in.
        let timeZone: TimeZone
        /// The locale the words are written in.
        let locale: Locale

        /// The calendar in the time zone the line is read in, as a countdown counts in it.
        var zonedCalendar: Calendar {
            TimestampFormat.zoned(calendar, in: timeZone)
        }
    }

    /// The app's words: running text.
    static let wordsLook = TextLook(.body)

    /// The arrival: running text that stands out, as the day is what people look for.
    static let arrivalLook = TextLook(.emphasis)

    /// The app's words where it can't deliver: running text, in the warning's colour.
    static let unavailableLook = TextLook(.body, coloring: .tone(.warning))

    /// The app's notes where it can't deliver, saying why: a supporting line, in the warning's colour.
    static let noteLook = TextLook(.secondary, coloring: .tone(.warning))

    /// The symbol before the app's words where it can't deliver, so that shows by more than its colour.
    static let unavailableSymbol = "exclamationmark.triangle.fill"

    /// How much time left turns a cut-off's countdown the warning's colour: the last hour, as a countdown's is unless
    /// an app says otherwise.
    static let cutoffWarning: TimeInterval = 3_600

    /// How a cut-off's countdown writes the time left: in hours and minutes, each minute, as a cut-off reads.
    static let cutoffStyle = CountdownText.Style.minutes

    /// The cut-off `option` shows the time left to at `now`: its own, in the full style, where the app gave words for
    /// it, the option can be delivered, and the cut-off is still to come; nil otherwise.
    static func cutoff(
        of option: DeliveryEstimate,
        style: DeliveryPromiseLine.Style,
        hasTitle: Bool,
        now: Date
    ) -> Date? {
        guard style == .full, hasTitle, option.isDeliverable, let cutoff = option.cutoff, cutoff > now else {
            return nil
        }
        return cutoff
    }

    /// The cut-offs a line of `options` in `style` counts down to, with the app's words for them where `hasTitle`:
    /// each option's that can be delivered, in the full style; none in the compact one.
    static func cutoffs(of options: [DeliveryEstimate], style: DeliveryPromiseLine.Style, hasTitle: Bool) -> [Date] {
        guard style == .full, hasTitle else { return [] }
        return options.filter(\.isDeliverable).compactMap(\.cutoff)
    }

    /// The style an arrival is written in at `now`: as ``ArrivalText`` writes one, days near now named.
    static func arrivalStyle(now: Date, calendar: Calendar, timeZone: TimeZone) -> ArrivalFormatStyle {
        ArrivalText.style(namesDays: true, now: now, calendar: calendar, timeZone: timeZone)
    }

    /// What VoiceOver reads of `option` at `moment`, in the order drawn: its words, its arrival in full words and its
    /// fee, then `cutoffTitle` and the time left to `cutoff`, where it shows one; or, where it can't be delivered, the
    /// app's words and notes.
    static func spokenParts(
        of option: DeliveryEstimate,
        cutoffTitle: Text?,
        cutoff: Date?,
        at moment: Moment
    ) -> [Text] {
        guard option.isDeliverable else {
            return [option.title].compactMap(\.self) + option.notes
        }
        var parts = [option.title].compactMap(\.self)
        if let arrival = option.arrival {
            let style = arrivalStyle(now: moment.now, calendar: moment.calendar, timeZone: moment.timeZone)
            parts.append(ViewAccessibility.Words.formatted(arrival, format: style.spoken).text(in: moment.locale))
        }
        if let fee = option.fee {
            parts.append(PriceFormat.spokenValue(fee).text(in: moment.locale))
        }
        if let cutoff, let cutoffTitle,
           let timeLeft = CountdownWords(cutoffStyle, now: moment.now, end: cutoff, calendar: moment.zonedCalendar) {
            parts.append(cutoffTitle)
            parts.append(timeLeft.spoken.text(in: moment.locale))
        }
        return parts
    }

    /// What VoiceOver hears of a line of `options` in `style` at `moment`: one element, every option's words in the
    /// order drawn, the time left read as it is when focused and never aloud as it changes; nothing for a line with no
    /// words.
    static func accessibility(
        _ options: [DeliveryEstimate],
        style: DeliveryPromiseLine.Style,
        cutoffTitle: Text?,
        at moment: Moment
    ) -> ViewAccessibility {
        let parts = options.flatMap { option in
            spokenParts(
                of: option,
                cutoffTitle: cutoffTitle,
                cutoff: cutoff(of: option, style: style, hasTitle: cutoffTitle != nil, now: moment.now),
                at: moment
            )
        }
        return SpokenList.joined(parts).map { .reading(.given($0)) } ?? .hidden
    }
}

/// When a delivery promise line draws again: as each day starts where it's shown, so its arrivals' named days, and what
/// VoiceOver reads of them, stay current; and before each cut-off it counts down to, as its countdown in minutes
/// updates, each whole minute counted back from the cut-off, then the cut-off itself, so the time left shown and read
/// changes as the countdown's does and a passed cut-off's line goes at once. With no cut-off, as in the compact style,
/// it draws again only at midnight.
struct DeliveryPromiseSchedule: TimelineSchedule {
    /// The cut-offs the line counts down to.
    let cutoffs: [Date]
    /// The calendar the days are counted in, in the time zone the line is shown in.
    let calendar: Calendar

    /// The schedule of a line counting down to `cutoffs`, its days counted in `calendar` in `timeZone`.
    init(cutoffs: [Date], calendar: Calendar, timeZone: TimeZone) {
        self.cutoffs = cutoffs
        self.calendar = TimestampFormat.zoned(calendar, in: timeZone)
    }

    /// The dates from `startDate`: it, then each update after it.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        let schedule = self
        return sequence(first: startDate) { schedule.update(after: $0) }
    }

    /// The update after `date`: the next whole minute before a cut-off still to come, counted back from it, the
    /// cut-off itself, or the start of the next day, whichever comes first.
    func update(after date: Date) -> Date? {
        let nextDay = calendar.dateInterval(of: .day, for: date)?.end
        let step = DeliveryPromiseLineLook.cutoffStyle.step(calendar: calendar, timeZone: calendar.timeZone)
        let nextMinute = cutoffs.compactMap { CountdownSchedule(end: $0, step: step).update(after: date) }.min()
        return [nextDay, nextMinute].compactMap(\.self).min()
    }
}

/// What a delivery promise line writes to the log, under "ui.delivery-promise-line": how many options it shows and
/// whether a cut-off shows, as it appears and as either changes. Never a date, a fee, a place or the app's words.
struct DeliveryPromiseLineEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.delivery-promise-line"

    /// Events written to `log`, under the delivery promise line's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The line shows `shown`: how many options, and whether a cut-off shows with them.
    func shown(_ shown: DeliveryPromiseLineLook.Shown) {
        log.debug("shown options=\(shown.options) hasCutoff=\(shown.hasCutoff)")
    }
}
