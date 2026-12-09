import Foundation

/// One emergency the kit told people about: an SOS from its start to its all-clear, or a missed check-in until the
/// person checks in. It says when it started and ended, and how the alerts to each recipient are getting on, for a
/// screen to show.
///
/// ```swift
/// if case .active(let incident) = sos.state {
///     for delivery in incident.deliveries {
///         row(for: delivery.recipient, sent: delivery.acceptedDate, status: delivery.status)
///     }
/// }
/// ```
public struct Incident: Sendable, Hashable, Codable, Identifiable {
    /// What kind of emergency it is.
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person asked for help.
        case sos
        /// The person didn't check in in time.
        case missedCheckIn
    }

    /// Identifies the incident, as every alert about it does in ``SafetyAlert/incidentID``.
    public var id: UUID
    /// What kind of emergency it is.
    public var kind: Kind
    /// When it started: when the SOS went, or when the missed check-in escalated.
    public var startDate: Date
    /// When the person said they're safe, or nil while it's ongoing.
    public var endDate: Date?
    /// How the alerts to each recipient are getting on, one for each, in the order the app gave them.
    public var deliveries: [Delivery]
    /// When the latest location went out with an alert, or nil when none has.
    public var lastLocationDate: Date?

    /// Creates an incident, as a preview or a test shows one.
    ///
    /// - Parameters:
    ///   - id: Identifies the incident.
    ///   - kind: What kind of emergency it is.
    ///   - startDate: When it started.
    ///   - endDate: When the person said they're safe, or nil while it's ongoing.
    ///   - deliveries: How the alerts to each recipient are getting on.
    ///   - lastLocationDate: When the latest location went out, or nil.
    public init(
        id: UUID,
        kind: Kind,
        startDate: Date,
        endDate: Date? = nil,
        deliveries: [Delivery],
        lastLocationDate: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate
        self.deliveries = deliveries
        self.lastLocationDate = lastLocationDate
    }

    /// The people it alerts, in the order the app gave them.
    public var recipients: [Recipient] {
        deliveries.map(\.recipient)
    }

    /// Whether it's still going on: the person hasn't said they're safe.
    public var isOngoing: Bool {
        endDate == nil
    }

    /// Whether its alerts failed everyone: the sender has accepted its first alert for no recipient, and the kit has
    /// given up on every one of them.
    public var hasFailedEveryone: Bool {
        !deliveries.isEmpty && deliveries.allSatisfy { delivery in
            guard delivery.acceptedDate == nil, case .failed = delivery.status else { return false }
            return true
        }
    }
}

extension Incident {
    /// How the alerts about an incident are getting on with one recipient.
    public struct Delivery: Sendable, Hashable, Codable {
        /// Who they're for.
        public var recipient: Recipient
        /// The kind of the latest alert for them: the one the status is about.
        public var alertKind: SafetyAlert.Kind
        /// How that alert is getting on.
        public var status: DeliveryStatus
        /// When the sender accepted the incident's first alert for them, the SOS or the missed check-in: when it was
        /// handed off for good, as ``AlertSender`` says. Nil while it hasn't been.
        public var acceptedDate: Date?

        /// Creates a delivery, as a preview or a test shows one.
        ///
        /// - Parameters:
        ///   - recipient: Who the alerts are for.
        ///   - alertKind: The kind of the latest alert for them.
        ///   - status: How that alert is getting on.
        ///   - acceptedDate: When the sender accepted the incident's first alert for them, or nil.
        public init(
            recipient: Recipient,
            alertKind: SafetyAlert.Kind,
            status: DeliveryStatus,
            acceptedDate: Date? = nil
        ) {
            self.recipient = recipient
            self.alertKind = alertKind
            self.status = status
            self.acceptedDate = acceptedDate
        }
    }

    /// How an alert is getting on with its recipient.
    ///
    /// The kit knows only what the app's ``AlertSender`` tells it: ``accepted(_:)`` means the sender took the alert
    /// for good, such as a server that keeps it until it's delivered, not that the recipient has seen it.
    public enum DeliveryStatus: Sendable, Hashable, Codable {
        /// Not tried yet: just raised, or behind an earlier alert to the same person.
        case waiting
        /// With the sender now.
        case sending
        /// The sender accepted it, at this date: it's on its way for good.
        case accepted(Date)
        /// It didn't go `failures` times, and goes again at `nextAttempt`.
        case retrying(failures: Int, nextAttempt: Date)
        /// It didn't go `failures` times, as many as the retry policy allows, and isn't tried again unless asked.
        case failed(failures: Int)
    }
}

extension Incident.DeliveryStatus {
    /// The status's name, for logs.
    var logName: String {
        switch self {
        case .waiting: "waiting"
        case .sending: "sending"
        case .accepted: "accepted"
        case .retrying: "retrying"
        case .failed: "failed"
        }
    }
}
