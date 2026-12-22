import Foundation

extension Duration {
    /// The time from `now` until `date`; negative once it has passed.
    static func time(until date: Date, from now: Date) -> Duration {
        .seconds(date.timeIntervalSince(now))
    }
}
