import Foundation
import NamusKitCore

extension Date {
    /// The date `duration` after this one.
    func adding(_ duration: Duration) -> Date {
        addingTimeInterval(duration.timeInterval)
    }
}
