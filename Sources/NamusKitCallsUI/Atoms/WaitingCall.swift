import Foundation

/// A second call beside the one a call screen shows: one ringing here during it, or one on hold.
///
/// A ``CallScreenModel`` keeps it in ``CallScreenModel/waitingCall``, for the screen to offer
/// ``CallScreenModel/answer(withCamera:)`` and ``CallScreenModel/decline()`` for a call that rings, and
/// ``CallScreenModel/swapCalls()`` for one on hold.
public struct WaitingCall: Sendable, Hashable, Identifiable {
    /// The call's identifier. The kit's logs write it only redacted.
    public let id: UUID
    /// Who the call is with. Mark someone who isn't ``ParticipantSummary/isKnown``, and show their
    /// ``ParticipantSummary/claimedName`` as their own.
    public var participant: ParticipantSummary
    /// Where it stands: ``CallStatus/incoming(hasVideo:)`` while it rings, ``CallStatus/onHold`` while it's held.
    public var status: CallStatus

    /// Creates a waiting call, for previews and tests: a model makes its own.
    public init(id: UUID, participant: ParticipantSummary, status: CallStatus) {
        self.id = id
        self.participant = participant
        self.status = status
    }

    /// Whether the call rings here, to answer or decline.
    public var isRinging: Bool {
        if case .incoming = status { true } else { false }
    }
}
