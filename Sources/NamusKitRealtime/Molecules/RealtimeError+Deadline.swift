import NamusKitCore

extension RealtimeError {
    /// The error for a wait held to a ``NamusKitCore/Deadline`` that stopped before its work ended: ``timedOut`` when
    /// its limit passed, ``cancelled`` when its task was cancelled.
    init(_ ending: Deadline.Ending) {
        self = switch ending {
        case .timedOut: .timedOut
        case .cancelled: .cancelled
        }
    }
}
