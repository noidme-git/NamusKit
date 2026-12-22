import Foundation
import Synchronization

/// The time now, as a test sets it: for the parts of the kit that read the date.
final class TestDate: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.date = Mutex(date)
    }

    /// The time now.
    var now: Date {
        date.withLock { $0 }
    }

    /// A clock to inject: it reads this date.
    var clock: @Sendable () -> Date {
        { self.now }
    }

    /// Moves the time on by `seconds`.
    func advance(by seconds: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}
