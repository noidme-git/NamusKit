import Foundation

extension CheckInTimer {
    /// A missed check-in handed to the escalation scheduler: the alert, dated when it goes, and who to.
    struct Escalation: Sendable, Hashable, Codable {
        /// The alert.
        var alert: SafetyAlert
        /// Who it goes to.
        var recipients: [Recipient]

        /// The incident the alert opens, which the scheduler holds it under.
        var incidentID: UUID {
            alert.incidentID
        }
    }

    /// A call to the escalation scheduler.
    enum EscalationCall: Sendable, Hashable {
        /// Arranges the missed check-in, replacing what's arranged for its incident.
        case schedule(Escalation)
        /// Removes what's arranged for the incident.
        case remove(incidentID: UUID)
    }

    /// What the escalation scheduler may hold, as far as the timer knows, and the next call that brings it to the
    /// missed check-in it should hold.
    ///
    /// A call that didn't confirm may have reached the scheduler all the same: the server took it and the answer was
    /// lost, or the call was cut off after the server took it. So a schedule's incident counts as possibly held from
    /// before the call goes, whatever comes of it, until a removal for it succeeds, or the schedule is confirmed while
    /// it's still the one wanted. Removing is always safe to repeat: the scheduler does nothing for an incident it
    /// doesn't hold.
    struct HeldEscalations: Sendable, Hashable, Codable {
        /// The missed check-in the scheduler confirmed it holds, exactly as it is; nil for none.
        private(set) var confirmed: Escalation?
        /// The incidents the scheduler may hold an alert for, without a confirmation of which: oldest first.
        private(set) var unconfirmed: [UUID] = []

        /// Whether the scheduler holds nothing the timer knows of.
        var isEmpty: Bool {
            confirmed == nil && unconfirmed.isEmpty
        }

        /// The next call that brings the scheduler to hold `target`, or nil when it holds it, or nothing for none: what
        /// it may hold for another incident is removed first, then the target is scheduled unless it's confirmed.
        func nextCall(toward target: Escalation?) -> EscalationCall? {
            let held = unconfirmed + [confirmed?.incidentID].compactMap(\.self)
            if let other = held.first(where: { $0 != target?.incidentID }) {
                return .remove(incidentID: other)
            }
            if let target, confirmed != target {
                return .schedule(target)
            }
            return nil
        }

        /// Notes that `call` is about to go: from now, the scheduler may hold a schedule's incident, with the old
        /// date or the new, whatever comes of the call.
        mutating func willMake(_ call: EscalationCall) {
            guard case .schedule(let escalation) = call else { return }
            if confirmed?.incidentID == escalation.incidentID {
                confirmed = nil
            }
            if !unconfirmed.contains(escalation.incidentID) {
                unconfirmed.append(escalation.incidentID)
            }
        }

        /// Notes that `call` succeeded, with `target` the missed check-in the scheduler should hold now: a removal
        /// clears its incident, and a schedule is confirmed only while it's still the target. One the target replaced
        /// on its way stays unconfirmed, so the next call schedules the target over it or removes it.
        mutating func didMake(_ call: EscalationCall, toward target: Escalation?) {
            switch call {
            case .remove(let incidentID):
                unconfirmed.removeAll { $0 == incidentID }
                if confirmed?.incidentID == incidentID {
                    confirmed = nil
                }
            case .schedule(let escalation):
                guard escalation == target else { return }
                confirmed = escalation
                unconfirmed.removeAll { $0 == escalation.incidentID }
            }
        }

        /// Keeps only the incidents the scheduler may hold, without what's confirmed of the alert and its recipients,
        /// as a data wipe does: they're still removed, and nothing personal is kept meanwhile.
        mutating func keepIncidentsOnly() {
            guard let confirmed else { return }
            if !unconfirmed.contains(confirmed.incidentID) {
                unconfirmed.append(confirmed.incidentID)
            }
            self.confirmed = nil
        }
    }
}
