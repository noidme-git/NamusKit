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

extension SafetyAlert.RetryPolicy {
    /// The standard waits without jitter, so a test knows when each retry comes: 2 seconds, then 4, 8 and so on.
    static let exact = SafetyAlert.RetryPolicy(jitter: 0)
}

extension AlertPolicy {
    /// No location updates, and retries without jitter, so the only timers are the ones a test is about.
    static let testing = AlertPolicy(locationUpdateInterval: nil, retry: .exact)
}

/// A location dated `date`, at a place whose digits no log may show: 48.8583701 north, 2.2944813 east, or the place
/// given.
func sampleLocation(at date: Date, latitude: Double = 48.858_370_1, longitude: Double = 2.294_481_3) -> Location {
    // The tests' coordinates are in range, so the force unwrap can't fail.
    Location(coordinate: Coordinate(latitude: latitude, longitude: longitude)!, accuracy: .meters(12), date: date)
}

/// A delivery as the tests expect one: for `recipient`, about an alert of kind `alertKind`, in `status`.
func delivery(
    _ recipient: Recipient,
    _ alertKind: SafetyAlert.Kind,
    _ status: Incident.DeliveryStatus,
    accepted: Date? = nil
) -> Incident.Delivery {
    Incident.Delivery(recipient: recipient, alertKind: alertKind, status: status, acceptedDate: accepted)
}

extension Incident.DeliveryStatus {
    /// Whether the sender has accepted the alert.
    var isAccepted: Bool {
        if case .accepted = self { true } else { false }
    }

    /// Whether the alert failed, and waits to be tried again.
    var isRetrying: Bool {
        if case .retrying = self { true } else { false }
    }
}
