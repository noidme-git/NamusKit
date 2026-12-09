import Foundation
import SwiftUI

/// A gallery's items from one day, month or year, under a heading: what a ``GalleryGrouping`` makes of the items.
///
/// ```swift
/// ForEach(grouping.sections(of: items, now: .now)) { section in
///     Section {
///         ForEach(section.items) { item in PhotoCell(item) }  // the app's own cell view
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
    /// What the heading says, kept as its parts so the sections a grouping makes compare without comparing `Text`.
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

    /// A section of `items` from `interval`, under a heading of the app's own: for a preview or a test of a gallery's
    /// grid and headings. A gallery shows the sections a ``GalleryGrouping`` makes, headed in the person's language.
    ///
    /// ```swift
    /// GallerySection(interval: DateInterval(start: .now, duration: 86_400), items: samples, title: Text("Today"))
    /// ```
    ///
    /// - Parameters:
    ///   - interval: The day, month or year the items are from.
    ///   - items: The items, in the order they show.
    ///   - title: The heading over the section.
    public init(interval: DateInterval, items: [MediaItem], title: Text) {
        self.init(interval: interval, items: items, heading: .title(title))
    }

    /// A section of `items` from `interval`, under `heading`.
    init(interval: DateInterval, items: [MediaItem], heading: GalleryHeading) {
        self.interval = interval
        self.items = items
        self.heading = heading
    }
}

/// What a gallery section's heading says.
enum GalleryHeading: Sendable, Equatable {
    /// "Today".
    case today
    /// "Yesterday".
    case yesterday
    /// A day, month or year, written in `style`, which carries the grouping's calendar and time zone; the person's
    /// language comes from the view's environment.
    case formatted(Date, Date.FormatStyle)
    /// A heading the app wrote, as for a preview.
    case title(Text)

    /// The heading as a view shows it.
    var text: Text {
        switch self {
        case .today:
            Words.today
        case .yesterday:
            Words.yesterday
        case .formatted(let date, let style):
            Text(date, format: style)
        case .title(let title):
            title
        }
    }
}
