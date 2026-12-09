import Foundation

/// Groups a gallery's items by the day, month or year they're from, each group under a heading: the sections of a
/// media grid.
///
/// ```swift
/// let grouping = GalleryGrouping(by: .month)
/// let sections = grouping.sections(of: items, now: .now)  // "June", "May", …, "December 2025"
/// ```
///
/// Days, months and years break in the grouping's calendar and its time zone, the person's own by default. Sections
/// and the items in each follow ``order``: newest first by default. Items from the same moment keep the order they
/// were given in.
public struct GalleryGrouping: Sendable, Hashable {
    /// How long a span of time one section holds.
    public enum Period: Sendable, Hashable, CaseIterable {
        /// A day: headed "Today", "Yesterday", or the day, such as "Monday 1 June".
        case day
        /// A calendar month: headed by its name, such as "June".
        case month
        /// A calendar year: headed by its number.
        case year
    }

    /// How long a span of time one section holds.
    public var period: Period
    /// The order of the sections and of the items in each: `.reverse` for newest first, `.forward` for oldest first.
    public var order: SortOrder
    /// The calendar, with its time zone, that days, months and years break in.
    public var calendar: Calendar

    /// Creates a grouping.
    ///
    /// - Parameters:
    ///   - period: How long a span of time one section holds; a month by default.
    ///   - order: The order of the sections and of the items in each; newest first by default.
    ///   - calendar: The calendar, with its time zone, that periods break in; the person's by default.
    public init(by period: Period = .month, order: SortOrder = .reverse, calendar: Calendar = .autoupdatingCurrent) {
        self.period = period
        self.order = order
        self.calendar = calendar
    }

    /// The items in sections, one for each day, month or year that has any, in ``order``; none for no items.
    ///
    /// A heading names a day or month in another year than `now`'s with its year, and the day of `now` and the one
    /// before as "Today" and "Yesterday"; an item dated after `now`, as a wrong clock can date one, is in a section
    /// of its own day, named like any other.
    ///
    /// - Parameters:
    ///   - items: The items, in any order.
    ///   - now: The present moment, which "Today", "Yesterday" and "this year" are counted from.
    /// - Returns: The sections.
    public func sections(of items: [MediaItem], now: Date) -> [GallerySection] {
        var groups: [Date: (interval: DateInterval, members: [(offset: Int, item: MediaItem)])] = [:]
        for (offset, item) in items.enumerated() {
            let interval = interval(containing: item.date)
            groups[interval.start, default: (interval: interval, members: [])].members.append((offset, item))
        }
        let isForward = order == .forward
        return groups.values
            .sorted { isForward ? $0.interval.start < $1.interval.start : $0.interval.start > $1.interval.start }
            .map { group in
                let members = group.members.sorted { first, second in
                    guard first.item.date != second.item.date else { return first.offset < second.offset }
                    return isForward ? first.item.date < second.item.date : first.item.date > second.item.date
                }
                return GallerySection(
                    interval: group.interval,
                    items: members.map(\.item),
                    heading: heading(for: group.interval.start, now: now)
                )
            }
    }

    /// The day, month or year `date` is in: the date alone, for a calendar that can't place it.
    func interval(containing date: Date) -> DateInterval {
        calendar.dateInterval(of: period.component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    /// The heading over the section that begins at `start`.
    func heading(for start: Date, now: Date) -> GalleryHeading {
        let isThisYear = calendar.isDate(start, equalTo: now, toGranularity: .year)
        let style = Date.FormatStyle(
            calendar: calendar,
            timeZone: calendar.timeZone,
            capitalizationContext: .standalone
        )
        switch period {
        case .day:
            if calendar.isDate(start, inSameDayAs: now) {
                return .today
            }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(start, inSameDayAs: yesterday) {
                return .yesterday
            }
            let day = isThisYear ? style.weekday(.wide).day().month(.wide) : style.day().month(.wide).year()
            return .formatted(start, day)
        case .month:
            return .formatted(start, isThisYear ? style.month(.wide) : style.month(.wide).year())
        case .year:
            return .formatted(start, style.year())
        }
    }
}

extension GalleryGrouping.Period {
    /// The calendar's name for the period.
    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .month: .month
        case .year: .year
        }
    }
}
