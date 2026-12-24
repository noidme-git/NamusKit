import Foundation
import NamusKitListings
import Testing

/// A saved search's alerts are due as its frequency says: as listings come, no sooner than a quiet period after the
/// last; at most once a day; at most once a week; or never.
struct SavedSearchScheduleTests {
    static let schedule = SavedSearchSchedule.standard

    /// `minutes` minutes after ``Samples/now``.
    static func minute(_ minutes: Int) -> Date {
        Samples.now.addingTimeInterval(Double(minutes) * 60)
    }

    @Test("A search with alerts off is never due", arguments: [nil, Samples.day(-30)])
    func offIsNeverDue(lastAlertDate: Date?) {
        #expect(Self.schedule.isDue(.off, lastAlertDate: lastAlertDate, at: Samples.now) == false)
    }

    @Test("A search that has never alerted is due at once", arguments: [
        SavedSearch.Alerts.asTheyCome, .daily, .weekly
    ])
    func neverAlertedIsDue(alerts: SavedSearch.Alerts) {
        #expect(Self.schedule.isDue(alerts, lastAlertDate: nil, at: Samples.now))
    }

    @Test("As they come: due again 15 minutes after the last alert, not sooner")
    func asTheyComeQuietPeriod() {
        let last = Samples.now
        #expect(Self.schedule.isDue(.asTheyCome, lastAlertDate: last, at: Self.minute(14)) == false)
        #expect(Self.schedule.isDue(.asTheyCome, lastAlertDate: last, at: Self.minute(15)))
    }

    @Test("Daily: due again a day after the last alert; weekly: a week after")
    func dailyAndWeekly() {
        let last = Samples.now
        #expect(Self.schedule.isDue(.daily, lastAlertDate: last, at: Samples.hour(23)) == false)
        #expect(Self.schedule.isDue(.daily, lastAlertDate: last, at: Samples.hour(24)))
        #expect(Self.schedule.isDue(.weekly, lastAlertDate: last, at: Samples.day(6)) == false)
        #expect(Self.schedule.isDue(.weekly, lastAlertDate: last, at: Samples.day(7)))
    }

    @Test("An app's own quiet period replaces the 15 minutes")
    func ownQuietPeriod() {
        let schedule = SavedSearchSchedule(quietPeriod: .seconds(5 * 60))
        #expect(schedule.isDue(.asTheyCome, lastAlertDate: Samples.now, at: Self.minute(4)) == false)
        #expect(schedule.isDue(.asTheyCome, lastAlertDate: Samples.now, at: Self.minute(5)))
    }

    @Test("A last alert dated after now, as when the device's clock was set back, makes the search due")
    func clockSetBack() {
        #expect(Self.schedule.isDue(.weekly, lastAlertDate: Samples.day(2), at: Samples.now))
    }
}
