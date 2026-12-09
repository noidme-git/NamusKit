import Foundation
import NamusKitPlaces

/// What the kit asks the app's ``AlertSender`` to tell one recipient: an SOS, where the person is while it's on, a
/// missed check-in, or the all-clear that ends either.
///
/// An alert holds what happened, never words: the sender writes them in the app's own voice and language. Alerts about
/// one emergency share an ``incidentID``, so the receiving side can show an SOS, its location updates and its all-clear
/// as one story.
public struct SafetyAlert: Sendable, Hashable, Codable, Identifiable {
    /// What an alert says.
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person asked for help.
        case sos
        /// Where the person is now, while their SOS or missed check-in is ongoing.
        case locationUpdate
        /// The person didn't check in in time.
        case missedCheckIn
        /// The person says they're safe: the SOS or missed check-in is over.
        case allClear
    }

    /// Identifies this alert: the same for every recipient and every try, so copies can be told apart from new alerts.
    public var id: UUID
    /// The emergency the alert is about: an SOS from its start to its all-clear, or one missed check-in.
    public var incidentID: UUID
    /// What it says.
    public var kind: Kind
    /// When it was raised, which is earlier than when it's sent if it waited for a retry.
    public var date: Date
    /// Where the person was when it was raised, or nil when that wasn't known in time.
    public var location: Location?

    /// Creates an alert.
    ///
    /// - Parameters:
    ///   - id: Identifies the alert; a new one by default.
    ///   - incidentID: The emergency it's about.
    ///   - kind: What it says.
    ///   - date: When it was raised.
    ///   - location: Where the person was, or nil.
    public init(id: UUID = UUID(), incidentID: UUID, kind: Kind, date: Date, location: Location? = nil) {
        self.id = id
        self.incidentID = incidentID
        self.kind = kind
        self.date = date
        self.location = location
    }
}

extension SafetyAlert.Kind {
    /// Whether the alert opens an incident: an SOS or a missed check-in.
    var opensIncident: Bool {
        self == .sos || self == .missedCheckIn
    }
}
