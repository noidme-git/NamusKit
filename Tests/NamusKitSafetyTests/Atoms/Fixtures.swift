import Foundation
import NamusKitCore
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
    static let exact = exactly(from: .seconds(2))

    /// Waits without jitter that start at `first` and double up to a minute, so a test knows when each retry comes.
    ///
    /// - Parameters:
    ///   - first: The first wait.
    ///   - maximumAttempts: The most times an alert is tried; nil never gives up.
    static func exactly(from first: Duration, maximumAttempts: Int? = nil) -> Self {
        let backoff = Backoff(initialDelay: first, maximumDelay: .seconds(60), jitter: 0)
        return Self(backoff: backoff, maximumAttempts: maximumAttempts)
    }
}

/// A file in the form the kit keeps its state in, version 1, whose content is `text` and not what was kept: a damaged
/// file, which the kit forgets.
func damagedFile(_ text: String) -> Data {
    Data([1]) + Data(text.utf8)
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
