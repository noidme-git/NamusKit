import Foundation

extension CheckInTimer {
    /// Where the check-ins stand, for a screen to show.
    ///
    /// ```
    /// idle ── start ──▶ waiting ── falls due ──▶ due ── grace runs out ──▶ escalated
    ///                     ▲  ▲                    │                           │
    ///                     │  └──── check in ──────┘                           │
    ///                     └──────────────── check in: the all-clear goes ─────┘
    /// ```
    ///
    /// A check-in that ends the plan, such as the one check-in of a ``Schedule/once(after:)`` schedule, goes back to
    /// ``idle`` instead of ``waiting(due:)``. Snoozing goes back to ``waiting(due:)`` with a later due date.
    public enum State: Sendable, Hashable {
        /// No check-ins are running.
        case idle
        /// The next check-in falls due at `due`; checking in now may count for it.
        case waiting(due: Date)
        /// The check-in fell due at `since`: the recipients are told at `escalatesAt` unless the person checks in
        /// first. It may stay here a few seconds past `escalatesAt` while it waits for a location.
        case due(since: Date, escalatesAt: Date)
        /// The person missed the check-in, and the recipients were told: the incident says how each one's alerts are
        /// getting on. Checking in sends the all-clear.
        case escalated(Incident)

        /// The state's name, for logs.
        var logName: String {
            switch self {
            case .idle: "idle"
            case .waiting: "waiting"
            case .due: "due"
            case .escalated: "escalated"
            }
        }
    }
}
