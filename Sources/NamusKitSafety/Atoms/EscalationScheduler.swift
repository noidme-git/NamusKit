import Foundation

/// Sends a missed check-in from outside the app, such as from the app's server, for the times the app can't: while
/// it's suspended or closed, or the phone is off or out of battery.
///
/// A ``CheckInTimer`` runs only while the app does, and a missed check-in happens to exactly the person who can't open
/// the app. Give the timer an escalation scheduler and it hands over each missed check-in ahead of time: the alert,
/// when it's due to go, and who to. The scheduler sends it then, unless the timer schedules it again or removes it
/// first, as it does when the person checks in, snoozes or stops the check-ins.
///
/// ```swift
/// struct ServerEscalationScheduler: EscalationScheduler {
///     let api: APIClient
///
///     func schedule(_ alert: SafetyAlert, at date: Date, to recipients: [Recipient]) async throws {
///         try await api.send(ScheduleMissedCheckIn(alert: alert, date: date, recipients: recipients.map(\.id)))
///     }
///
///     func removeAlert(forIncident incidentID: UUID) async throws {
///         try await api.send(CancelMissedCheckIn(incidentID: incidentID))
///     }
/// }
/// ```
///
/// The timer schedules the alert for the latest moment it would send it itself: once the grace period has run out
/// and the wait for a location too. When the app is running then, the timer sends the same alert a moment before,
/// with the same ``SafetyAlert/id`` and ``SafetyAlert/incidentID``, so the receiving side keeps one and drops the
/// other. A call that fails is tried again as the timer's retry policy says, and the latest change always wins.
///
/// The timer makes one call at a time and never cuts one off: it waits for each answer, as a call cut off may have
/// reached the server all the same. For the same reason, a schedule that throws counts as possibly held: the timer
/// removes its incident once it's no longer wanted, and keeps trying until a removal succeeds, across launches and a
/// data wipe. So make ``removeAlert(forIncident:)`` succeed for an incident the server doesn't hold, and
/// ``schedule(_:at:to:)`` replace what it holds for the incident, so either can be made again safely.
public protocol EscalationScheduler: Sendable {
    /// Arranges for `alert` to go to `recipients` at `date`, replacing what was arranged before for its incident.
    ///
    /// - Parameters:
    ///   - alert: The missed check-in, with no location: the scheduler sends it as it is.
    ///   - date: When it goes, unless it's scheduled again or removed first.
    ///   - recipients: Who it goes to.
    /// - Throws: Any error when it couldn't be arranged; the timer tries again later.
    func schedule(_ alert: SafetyAlert, at date: Date, to recipients: [Recipient]) async throws

    /// Removes the alert arranged for the incident `incidentID`, so it doesn't go. Does nothing when none is, or it
    /// has gone.
    ///
    /// - Throws: Any error when it couldn't be removed; the timer tries again later.
    func removeAlert(forIncident incidentID: UUID) async throws
}
