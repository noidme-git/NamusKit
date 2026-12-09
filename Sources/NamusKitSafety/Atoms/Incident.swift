import Foundation

/// One emergency the kit told people about: an SOS from its start to its all-clear, or a missed check-in until the
/// person checks in. It says when it started and ended, and how the alerts to each recipient are getting on, for a
/// screen to show.
///
/// ```swift
/// if case .active(let incident) = sos.state {
///     for delivery in incident.deliveries {
///         row(for: delivery.recipient, reached: delivery.reachedDate, status: delivery.status)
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

    /// Whether it reached nobody: no recipient has had its first alert, and the kit has given up on every one of them.
    public var hasReachedNobody: Bool {
        !deliveries.isEmpty && deliveries.allSatisfy { delivery in
            guard delivery.reachedDate == nil, case .failed = delivery.status else { return false }
            return true
        }
    }
}

extension Incident {
    /// How the alerts about an incident are getting on with one recipient.
    public struct Delivery: Sendable, Hashable, Codable {
        /// Who they're for.
        public var recipient: Recipient
        /// The latest alert for them: the one the status is about.
        public var alert: SafetyAlert.Kind
        /// How that alert is getting on.
        public var status: Status
        /// When the incident's first alert, the SOS or the missed check-in, reached them, or nil while it hasn't.
        public var reachedDate: Date?

        /// Creates a delivery, as a preview or a test shows one.
        ///
        /// - Parameters:
        ///   - recipient: Who the alerts are for.
        ///   - alert: The latest alert for them.
        ///   - status: How that alert is getting on.
        ///   - reachedDate: When the incident's first alert reached them, or nil.
        public init(recipient: Recipient, alert: SafetyAlert.Kind, status: Status, reachedDate: Date? = nil) {
            self.recipient = recipient
            self.alert = alert
            self.status = status
            self.reachedDate = reachedDate
        }

        /// How an alert is getting on with its recipient.
        public enum Status: Sendable, Hashable, Codable {
            /// Not tried yet: just raised, or behind an earlier alert to the same person.
            case waiting
            /// With the sender now.
            case sending
            /// The sender took it, at this date.
            case delivered(Date)
            /// It didn't go `failures` times, and goes again at `nextAttempt`.
            case retrying(failures: Int, nextAttempt: Date)
            /// It didn't go `failures` times, as many as the retry policy allows, and isn't tried again unless asked.
            case failed(failures: Int)
        }
    }
}

extension Incident.Delivery.Status {
    /// The status's name, for logs.
    var logName: String {
        switch self {
        case .waiting: "waiting"
        case .sending: "sending"
        case .delivered: "delivered"
        case .retrying: "retrying"
        case .failed: "failed"
        }
    }
}
