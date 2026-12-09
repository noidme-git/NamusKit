import Foundation

/// A moment, on two clocks: the monotonic time since the mesh began, for its timers, and the date, for the timestamps
/// in packets that other devices compare with their own clocks.
struct Moment: Sendable, Hashable {
    var elapsed: Duration
    var date: Date

    /// The date in milliseconds since 1970, as packets carry it.
    var timestamp: UInt64 {
        UInt64(max(0, (date.timeIntervalSince1970 * 1000).rounded()))
    }
}
