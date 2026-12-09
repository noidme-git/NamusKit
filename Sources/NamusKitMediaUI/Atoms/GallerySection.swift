import Foundation
import SwiftUI

/// A gallery's items from one day, month or year, under a heading: what a ``GalleryGrouping`` makes of the items.
///
/// ```swift
/// ForEach(grouping.sections(of: items, now: .now)) { section in
///     Section {
///         ForEach(section.items) { item in Thumbnail(item) }
///     } header: {
///         section.title
///     }
/// }
/// ```
public struct GallerySection: Sendable, Identifiable, Equatable {
    /// The day, month or year the section's items are from, in the grouping's calendar.
    public let interval: DateInterval
    /// The section's items, in the grouping's order.
    public let items: [MediaItem]
    /// What the heading says, kept as its parts so sections compare without comparing `Text`.
    let heading: GalleryHeading

    /// The section's identifier: the moment its day, month or year begins.
    public var id: Date {
        interval.start
    }

    /// The heading over the section, in the person's language: "Today" and "Yesterday", a day such as "Monday 1 June",
    /// a month such as "June", or a year; with the year for a day or month in another year.
    public var title: Text {
        heading.text
    }

    /// A section of `items` from `interval`, under `heading`.
    init(interval: DateInterval, items: [MediaItem], heading: GalleryHeading) {
        self.interval = interval
        self.items = items
        self.heading = heading
    }
}

/// What a gallery section's heading says.
enum GalleryHeading: Sendable, Hashable {
    /// "Today".
    case today
    /// "Yesterday".
    case yesterday
    /// A day, month or year, written in `style`, which carries the grouping's calendar and time zone; the person's
    /// language comes from the view's environment.
    case formatted(Date, Date.FormatStyle)

    /// The heading as a view shows it.
    var text: Text {
        switch self {
        case .today:
            Words.today
        case .yesterday:
            Words.yesterday
        case .formatted(let date, let style):
            Text(date, format: style)
        }
    }
}
