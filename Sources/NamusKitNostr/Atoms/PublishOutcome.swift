import NamusKitRealtime

/// What came of publishing an event to one relay.
///
/// ```swift
/// switch await relay.publish(event) {
/// case .accepted:
///     markSent()
/// case .refused(let reason) where reason.code == .rateLimited:
///     retryLater()
/// case .refused, .failed, .timedOut:
///     tryAnotherRelay()
/// }
/// ```
public enum PublishOutcome: Sendable, Hashable {
    /// The relay has the event: it said OK, perhaps with a reason such as `duplicate:` when it had it already.
    case accepted(RelayReason)

    /// The relay refused the event, and said why. A ``RelayReason/Code/rateLimited`` refusal may pass if the event is
    /// sent again later; most others won't.
    case refused(RelayReason)

    /// The event wasn't confirmed: it couldn't be written to the relay's connection, which was closed or stopped, or
    /// whose queue was full, or the publishing task was cancelled.
    case failed(RealtimeError)

    /// The relay didn't answer within the relay's ``Relay/Configuration/publishTimeout``: it may or may not have the
    /// event. Or the event got no write from the relay's write budget within the pacing's ``Relay/Pacing/maximumWait``,
    /// and wasn't sent.
    case timedOut

    /// Whether the relay has the event.
    public var isAccepted: Bool {
        if case .accepted = self { true } else { false }
    }
}

extension PublishOutcome: CustomStringConvertible {
    /// The outcome with the relay's code or the connection's error, never the relay's message: safe to log.
    public var description: String {
        switch self {
        case .accepted(let reason): "accepted (\(reason))"
        case .refused(let reason): "refused (\(reason))"
        case .failed(let error): "failed (\(error))"
        case .timedOut: "timed out"
        }
    }
}
