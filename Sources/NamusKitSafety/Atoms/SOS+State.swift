import Foundation

extension SOS {
    /// Where the person's SOS stands, for a screen to show.
    ///
    /// ```
    /// idle ── start ──▶ countingDown ── countdown ends ──▶ active ── stop ──▶ ended
    ///   ▲                    │ cancel                        │ ▲
    ///   └────────────────────┘                 failed everyone │ │ retry
    ///                                                          ▼ │
    ///                                                 failed(.notSent)
    /// ```
    ///
    /// A start with no one to alert fails with ``Failure/noRecipients`` instead. A new start from ``ended(_:)`` or
    /// ``failed(_:)`` counts down again.
    public enum State: Sendable, Hashable {
        /// No SOS: nothing is counting down or going.
        case idle
        /// Counting down to the SOS, which goes at `until` unless the person cancels it first. It may stay here a few
        /// seconds past `until` while it waits for a location.
        case countingDown(until: Date)
        /// The SOS went, or is going: the incident says how each recipient's alerts are getting on.
        case active(Incident)
        /// The person said they're safe: the all-clear went, or is going, to every recipient.
        case ended(Incident)
        /// The SOS couldn't go, for the reason given.
        case failed(Failure)

        /// The incident the SOS raised, ongoing or ended; nil while there's none.
        public var incident: Incident? {
            switch self {
            case .active(let incident), .ended(let incident), .failed(.notSent(let incident)): incident
            case .idle, .countingDown, .failed(.noRecipients): nil
            }
        }

        /// Whether the SOS is ongoing: counting down, or going until the person says they're safe.
        public var isOngoing: Bool {
            switch self {
            case .countingDown, .active, .failed(.notSent): true
            case .idle, .ended, .failed(.noRecipients): false
            }
        }

        /// The state's name, for logs.
        var logName: String {
            switch self {
            case .idle: "idle"
            case .countingDown: "countingDown"
            case .active: "active"
            case .ended: "ended"
            case .failed(.noRecipients): "failed(noRecipients)"
            case .failed(.notSent): "failed(notSent)"
            }
        }
    }

    /// Why an SOS couldn't go.
    public enum Failure: Sendable, Hashable {
        /// There was no one to alert.
        case noRecipients
        /// The SOS couldn't be sent to anyone: the retry policy gave up on every recipient before the sender accepted
        /// it for any. It's still ongoing: ``SOS/retry()`` tries again, and ``SOS/stop()`` ends it.
        case notSent(Incident)
    }
}
