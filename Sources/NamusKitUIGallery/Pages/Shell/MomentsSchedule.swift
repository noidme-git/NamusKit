import NamusKitUI
import SwiftUI

/// When a page draws what hangs on moments it knows again: as it shows, then at each of those moments still to come,
/// such as a match expiring or a sale starting and ending. In between, the countdowns and rings it holds keep their own
/// time. An explicit schedule of the moments alone would draw its first frame at the first moment still to come, as if
/// the page already stood then.
struct MomentsSchedule: TimelineSchedule, Equatable {
    /// The moments, in no order.
    let moments: [Date]

    /// `startDate`, then each moment after it, the soonest first.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        [startDate] + Set(moments.filter { $0 > startDate }).sorted()
    }
}
