import Foundation
import NamusKitCore

/// When a saved search's alerts are due, as its ``SavedSearch/alerts`` say, counted from its last alert:
///
/// - ``SavedSearch/Alerts/asTheyCome``: as new listings come, but no sooner than ``quietPeriod`` after the last
///   alert, so listings that come close together make one alert;
/// - ``SavedSearch/Alerts/daily``: at most once a day;
/// - ``SavedSearch/Alerts/weekly``: at most once a week;
/// - ``SavedSearch/Alerts/off``: never.
///
/// A search that has never alerted is due at once, and so is one whose last alert is dated after now, as when the
/// device's clock was set back. ``ListingCenter`` checks the searches due as ``ListingCenter/checkSavedSearches()``
/// runs, by its policy's ``ListingCenter/Policy/alertSchedule``.
///
/// Pure value code: the same dates give the same answer, and it doesn't log.
public struct SavedSearchSchedule: Sendable, Hashable {
    /// The least time between two alerts of a search whose alerts come as listings do.
    public var quietPeriod: Duration

    /// Creates a schedule.
    ///
    /// - Parameter quietPeriod: The least time between two alerts of a search whose alerts come as listings do; 15
    ///   minutes by default.
    public init(quietPeriod: Duration = .seconds(15 * 60)) {
        self.quietPeriod = quietPeriod
    }

    /// Alerts as they come with a 15-minute quiet period, once a day, or once a week.
    public static let standard = SavedSearchSchedule()

    /// Whether a search whose alerts are `alerts`, and which last alerted at `lastAlertDate`, may alert at `date`.
    ///
    /// - Parameters:
    ///   - alerts: How often the search's alerts come.
    ///   - lastAlertDate: When the search last alerted; nil when it never has.
    ///   - date: The date now.
    public func isDue(_ alerts: SavedSearch.Alerts, lastAlertDate: Date?, at date: Date) -> Bool {
        guard let interval = interval(for: alerts) else { return false }
        guard let lastAlertDate, lastAlertDate <= date else { return true }
        return date.timeIntervalSince(lastAlertDate) >= interval.timeInterval
    }

    /// The least time between two alerts of a search whose alerts are `alerts`: the quiet period as they come, a day,
    /// or a week; nil when they're off.
    public func interval(for alerts: SavedSearch.Alerts) -> Duration? {
        switch alerts {
        case .off: nil
        case .asTheyCome: quietPeriod
        case .daily: .seconds(86_400)
        case .weekly: .seconds(7 * 86_400)
        }
    }
}
