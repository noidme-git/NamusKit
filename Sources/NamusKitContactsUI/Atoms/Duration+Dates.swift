import Foundation

extension Duration {
    /// The duration in seconds, as Foundation's dates count them.
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    /// The time from `now` until `date`; negative once it has passed.
    static func time(until date: Date, from now: Date) -> Duration {
        .seconds(date.timeIntervalSince(now))
    }
}
