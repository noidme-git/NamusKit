import Foundation

/// The conversions of a `Duration` to the plain numbers system APIs and binary formats count time in.
///
/// Both count from the duration's attoseconds, so they hold for every duration, one with more whole seconds than an
/// `Int64` counts included, as one made from a number a file's header gave can have.
extension Duration {
    /// The duration in seconds, with its fraction, as Foundation counts time: for moving a `Date` by it, or for an API
    /// that takes a `TimeInterval`.
    ///
    /// Whole seconds are exact up to 2^53 of them, as `TimeInterval` counts them, and the fraction is added to them.
    package var timeInterval: TimeInterval {
        let (seconds, rest) = attoseconds.quotientAndRemainder(dividingBy: Self.attosecondsPerSecond)
        return TimeInterval(seconds) + TimeInterval(rest) / 1e18
    }

    /// The duration in whole milliseconds, rounded to the nearest: zero for a negative one, and `UInt64.max` for one
    /// too long to count in a `UInt64`, as a duration read from a file's header can be.
    package var wholeMilliseconds: UInt64 {
        guard attoseconds > 0 else { return 0 }
        let (whole, rest) = attoseconds.quotientAndRemainder(dividingBy: Self.attosecondsPerMillisecond)
        return UInt64(clamping: rest * 2 >= Self.attosecondsPerMillisecond ? whole + 1 : whole)
    }

    /// The attoseconds in a second.
    private static let attosecondsPerSecond: Int128 = 1_000_000_000_000_000_000

    /// The attoseconds in a millisecond.
    private static let attosecondsPerMillisecond: Int128 = 1_000_000_000_000_000
}
