import Foundation
import NamusKitCalls
import NamusKitContacts
import NamusKitUI

/// One call in the history: who it was with, which way it went, and how and when it ended.
///
/// A ``CallHistoryModel`` keeps a record of every call that ends, and shows runs of them as `CallSummary` entries;
/// ``CallHistoryModel/records(in:)`` gives an entry's records back, for a screen with each call's details.
public struct CallRecord: Sendable, Hashable, Identifiable {
    /// The call's identifier, as NamusKitCalls gave it. The kit's logs write it only redacted.
    public let id: UUID
    /// Who the call was with. The kit's logs write it only redacted.
    public var handle: CallHandle
    /// The name the caller gave an incoming call, cleaned as a contact's name is when it's recorded; nil for an
    /// outgoing call, or one without a name.
    ///
    /// Nobody checked it: show it marked as the caller's own, beside the name the ``ParticipantDirectory`` gives, never
    /// as the name itself (see ``ParticipantSummary/claimedName``). The kit's logs never write it.
    public var claimedName: String?
    /// Which way the call went.
    public var direction: Call.Direction
    /// Whether it was a video call.
    public var hasVideo: Bool
    /// When the call began: when it started ringing, either way.
    public var startDate: Date
    /// When the call first connected, or nil if it never did.
    public var connectedDate: Date?
    /// When the call ended.
    public var endedDate: Date
    /// Why the call ended.
    public var endReason: CallEndReason

    /// Creates a record.
    ///
    /// - Parameters:
    ///   - id: The call's identifier.
    ///   - handle: Who the call was with.
    ///   - claimedName: The name the caller gave an incoming call; none by default.
    ///   - direction: Which way it went.
    ///   - hasVideo: Whether it was a video call; false by default.
    ///   - startDate: When it began.
    ///   - connectedDate: When it first connected; nil, the default, if it never did.
    ///   - endedDate: When it ended.
    ///   - endReason: Why it ended.
    public init(
        id: UUID,
        handle: CallHandle,
        claimedName: String? = nil,
        direction: Call.Direction,
        hasVideo: Bool = false,
        startDate: Date,
        connectedDate: Date? = nil,
        endedDate: Date,
        endReason: CallEndReason
    ) {
        self.id = id
        self.handle = handle
        self.claimedName = claimedName
        self.direction = direction
        self.hasVideo = hasVideo
        self.startDate = startDate
        self.connectedDate = connectedDate
        self.endedDate = endedDate
        self.endReason = endReason
    }

    /// The record of a call that ended, or nil for one that hasn't.
    ///
    /// The name an incoming call carried is the caller's claim, cleaned as a profile's name is, so the history keeps
    /// at most a contact name's length of it, without hidden or reordering characters. An outgoing call's name came
    /// from the app, which names the person again as the record shows.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - startDate: When it began, as the history saw it start; nil when it didn't, so the call's connected or ended
    ///     date stands in.
    ///   - now: The date that stands in for an ended date the call doesn't have.
    init?(_ call: Call, startDate: Date?, now: Date) {
        guard case .ended(let reason) = call.state else { return nil }
        let endedDate = call.endedDate ?? now
        self.init(
            id: call.id,
            handle: call.handle,
            claimedName: call.direction == .incoming ? Profile(name: call.displayName).name : nil,
            direction: call.direction,
            hasVideo: call.hasVideo,
            startDate: min(startDate ?? call.connectedDate ?? endedDate, endedDate),
            connectedDate: call.connectedDate,
            endedDate: endedDate,
            endReason: reason
        )
    }

    /// How long the call was through, or nil if it never connected. Never negative.
    public var duration: Duration? {
        guard let connectedDate else { return nil }
        return .seconds(max(endedDate.timeIntervalSince(connectedDate), 0))
    }

    /// How the call ended, as its screen said it.
    public var ending: CallEnding {
        CallEnding(reason: endReason, direction: direction, duration: duration)
    }

    /// How the call went for the person viewing, in a calls list's words.
    public var outcome: CallSummary.Outcome {
        ending.outcome
    }
}
