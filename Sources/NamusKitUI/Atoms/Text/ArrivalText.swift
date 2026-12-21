import SwiftUI

/// When something arrives, as a line of its own: "Today" or "Tomorrow", the weekday's name for the five days after
/// that, and a date from then on, "Tue, 24 Dec"; a range shows its first and last day, "24 – 26 Dec".
///
/// The days are counted in the environment's calendar and time zone and written in its locale, by the system's own
/// date formats, with no words of the kit's, and the date's order is the reader's. The line starts with a capital and
/// is written again as each day starts where it's shown, so "Tomorrow" turns "Today" at midnight. An unknown arrival
/// draws nothing. VoiceOver reads the days in full words, such as "Thursday, 24 December" or "24 – 26 December".
///
/// ```swift
/// ArrivalText(estimate.arrival)                   // Tomorrow, or 24 – 26 Dec
/// ArrivalText(order.arrival, namesDays: false)    // Thu, 24 Dec
/// ```
///
/// To put the days in a sentence of the app's own, use the format instead: `Text("Arrives \(range, format:
/// .arrival)")` reads "Arrives tomorrow". The view only draws, and writes nothing to the log: a date is never logged.
///
/// - Made of: `Text` formatting the days with ``ArrivalFormatStyle``.
/// - Used by: ``DeliveryPromiseLine``, which writes its arrivals in the same style, ``LocationCard``, which writes a
///   courier's on another day in it, ``LiveProgressTemplate``, and an app's order rows and tracking.
public struct ArrivalText: View {
    private let arrival: ClosedRange<Date>?
    private let namesDays: Bool

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    /// Creates the text of an arrival.
    ///
    /// - Parameters:
    ///   - arrival: The first and last day it may arrive on; a single day is a range from that day to itself. Nil
    ///     while it's unknown, which draws nothing.
    ///   - namesDays: Whether days near now are named, "Tomorrow" or "Monday", rather than written as dates; true by
    ///     default.
    public init(_ arrival: ClosedRange<Date>?, namesDays: Bool = true) {
        self.arrival = arrival
        self.namesDays = namesDays
    }

    /// The arrival.
    public var body: some View {
        if let arrival {
            TimelineView(CalendarBoundarySchedule(.day, calendar: calendar, timeZone: timeZone)) { context in
                let style = Self.style(namesDays: namesDays, now: context.date, calendar: calendar, timeZone: timeZone)
                ViewAccessibility.Words.formatted(arrival, format: style)
                    .text(in: locale)
                    .viewAccessibility(Self.accessibility(arrival, style: style))
            }
        }
    }

    /// The style the view writes in at `now`: at the start of its own line, so a named day takes a capital.
    nonisolated static func style(
        namesDays: Bool,
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> ArrivalFormatStyle {
        ArrivalFormatStyle(
            namesDays: namesDays,
            calendar: calendar,
            timeZone: timeZone,
            now: now,
            capitalizationContext: .beginningOfSentence
        )
    }

    /// What VoiceOver reads of `arrival` written in `style`: the days in full words.
    static func accessibility(_ arrival: ClosedRange<Date>, style: ArrivalFormatStyle) -> ViewAccessibility {
        .reading(.formatted(arrival, format: style.spoken))
    }
}

#Preview {
    let day: TimeInterval = 24 * 60 * 60
    ThemesPreview {
        VStack(alignment: .leading) {
            ArrivalText(Date.now...Date.now)
            ArrivalText(Date.now.addingTimeInterval(day)...Date.now.addingTimeInterval(day))
            ArrivalText(Date.now.addingTimeInterval(3 * day)...Date.now.addingTimeInterval(3 * day))
            ArrivalText(Date.now.addingTimeInterval(9 * day)...Date.now.addingTimeInterval(9 * day))
            ArrivalText(Date.now.addingTimeInterval(2 * day)...Date.now.addingTimeInterval(4 * day))
            ArrivalText(Date.now...Date.now.addingTimeInterval(2 * day), namesDays: false)
        }
    }
}
