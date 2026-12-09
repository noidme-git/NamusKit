import Foundation
import NamusKitPlaces
import NamusKitSafety

/// The date the tests' clocks start at: 1 January 2026, 00:00 UTC, as `ManualClock` starts by default.
let testStartDate = Date(timeIntervalSince1970: 1_767_225_600)

extension Recipient {
    /// People the tests alert. Their identifiers hold "zebra", which no log may show.
    static let sam = Recipient(id: "zebra-sam")
    static let ana = Recipient(id: "zebra-ana")
    static let kim = Recipient(id: "zebra-kim")
}

/// A location dated `date`, at a place whose digits no log may show: 48.8583701 north, 2.2944813 east, or the place
/// given.
func sampleLocation(at date: Date, latitude: Double = 48.858_370_1, longitude: Double = 2.294_481_3) -> Location {
    // The tests' coordinates are in range, so the force unwrap can't fail.
    Location(coordinate: Coordinate(latitude: latitude, longitude: longitude)!, accuracy: .meters(12), date: date)
}

/// A delivery as the tests expect one: for `recipient`, about `alert`, in `status`.
func delivery(
    _ recipient: Recipient,
    _ alert: SafetyAlert.Kind,
    _ status: Incident.Delivery.Status,
    reached: Date? = nil
) -> Incident.Delivery {
    Incident.Delivery(recipient: recipient, alert: alert, status: status, reachedDate: reached)
}
