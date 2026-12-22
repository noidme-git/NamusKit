import SwiftUI

/// When a view whose state changes at moments the app gives updates: now, then each of those moments still to come, in
/// order, and no other time.
///
/// For a view that shows a phase of the app's own dates, such as a deal that opens at its start and ends at its end,
/// or an auction that closes: it draws again exactly as its phase changes, and never in between, so it costs nothing
/// while it waits. A view counting the time left uses ``CountdownSchedule``, which also updates each minute.
///
/// - Used by: ``DealCard`` and ``BidPanel``.
struct MomentSchedule: TimelineSchedule {
    /// The moments the view's state changes at, in order, without repeats.
    let moments: [Date]

    /// The schedule of `moments`, in any order; a moment given twice is one update.
    init(_ moments: [Date]) {
        self.moments = Array(Set(moments)).sorted()
    }

    /// The dates from `startDate`: it, then each moment after it.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        [startDate] + moments.filter { $0 > startDate }
    }
}
