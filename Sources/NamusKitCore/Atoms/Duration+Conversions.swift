import Foundation

/// The conversions of a `Duration` to the plain numbers system APIs and binary formats count time in.
extension Duration {
    /// The duration in seconds, with its fraction, as Foundation counts time: for moving a `Date` by it, or for an API
    /// that takes a `TimeInterval`.
    package var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }

    /// The duration in whole milliseconds, rounded to the nearest: zero for a negative one, and `UInt64.max` for one
    /// too long to count in a `UInt64`, as a duration read from a file's header can be.
    package var wholeMilliseconds: UInt64 {
        let (seconds, attoseconds) = components
        guard seconds >= 0 else { return 0 }
        let fraction = UInt64(max(0, (Double(attoseconds) / 1e15).rounded()))
        let (whole, wholeOverflows) = UInt64(seconds).multipliedReportingOverflow(by: 1_000)
        let (total, totalOverflows) = whole.addingReportingOverflow(fraction)
        return wholeOverflows || totalOverflows ? .max : total
    }
}
