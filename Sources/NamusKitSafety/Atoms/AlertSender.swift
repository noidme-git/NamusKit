/// Sends the kit's alerts the app's own way: through its messaging, a server that sends texts, push notifications, or
/// anything else that reaches the people it chose.
///
/// The kit hands it one alert at a time for each recipient, an incident's alerts in the order they were raised, and the
/// same alert again after a failure. It turns each alert into the app's own words, in the person's language, and sends
/// them.
///
/// Alerts about different incidents can arrive out of order: a new SOS goes at once, before an earlier incident's
/// all-clear that waits to be tried again. So word each alert with when it was raised, from its ``SafetyAlert/date``,
/// such as "safe as of 10:05", and send its ``SafetyAlert/incidentID`` with it, so the receiving side ties it to its
/// own incident and a late all-clear never reads as the end of a newer SOS.
///
/// ```swift
/// struct MessagingAlertSender: AlertSender {
///     let messenger: Messenger
///
///     func send(_ alert: SafetyAlert, to recipient: Recipient) async throws {
///         try await messenger.send(SafetyMessage(alert), to: recipient.id)
///     }
/// }
/// ```
///
/// Return once the alert is on its way for good: taken by a server that keeps it until it's delivered, or received.
/// Throw when it isn't, and the kit tries again after a wait, as its retry policy says, and shows each failure in the
/// ``Incident``. An alert can reach a recipient more than once, such as when a send succeeded but its answer was lost:
/// its ``SafetyAlert/id`` is the same in every copy, so the receiving side can drop the extra ones.
public protocol AlertSender: Sendable {
    /// Sends `alert` to `recipient`.
    ///
    /// - Parameters:
    ///   - alert: What to say: an SOS, a location update, a missed check-in, or an all-clear.
    ///   - recipient: Who to say it to.
    /// - Throws: Any error when the alert didn't go; the kit tries again later.
    func send(_ alert: SafetyAlert, to recipient: Recipient) async throws
}
