import Foundation

/// The conversions of a `Duration` to the plain numbers system APIs and binary formats count time in.
extension Duration {
    /// The duration in seconds, with its fraction, as Foundation counts time: for moving a `Date` by it, or for an API
    /// that takes a `TimeInterval`.
    package var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }

    /// The duration in whole milliseconds, rounded to the nearest; zero for a negative one.
    package var wholeMilliseconds: UInt64 {
        let (seconds, attoseconds) = components
        guard seconds >= 0 else { return 0 }
        let milliseconds = (Double(attoseconds) / 1e15).rounded()
        return UInt64(seconds) * 1000 + UInt64(max(0, milliseconds))
    }
}
