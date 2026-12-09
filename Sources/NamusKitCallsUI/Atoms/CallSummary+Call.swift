import Foundation
import NamusKitCalls
import NamusKitUI

extension CallSummary.Direction {
    /// The direction of a NamusKitCalls call, in a calls list's words: the same two.
    public init(_ direction: Call.Direction) {
        switch direction {
        case .outgoing: self = .outgoing
        case .incoming: self = .incoming
        }
    }
}

extension CallSummary.Outcome {
    /// How a call that ended went for the person viewing, by the table in `CallSummary`'s documentation.
    ///
    /// A call that was through is answered however it ended. Otherwise the reason decides, in the words that fit the
    /// call's direction: an incoming call nobody answered here is missed whoever gave up first, and an outgoing one the
    /// other person didn't take is unanswered.
    ///
    /// ```swift
    /// CallSummary.Outcome(endReason: .unanswered, direction: .incoming, wasConnected: false)  // .missed
    /// ```
    ///
    /// - Parameters:
    ///   - endReason: Why the call ended.
    ///   - direction: Which way it went.
    ///   - wasConnected: Whether it was through before it ended.
    public init(endReason: CallEndReason, direction: Call.Direction, wasConnected: Bool) {
        if wasConnected {
            self = .answered
            return
        }
        switch endReason {
        case .declined, .declinedElsewhere, .remoteDeclined:
            self = .declined
        case .answeredElsewhere:
            self = .answered
        case .hungUp:
            self = direction == .incoming ? .missed : .cancelled
        case .unanswered, .remoteHungUp, .silenced, .busy, .remoteBusy, .couldNotConnect, .connectionLost, .failed:
            self = direction == .incoming ? .missed : .unanswered
        }
    }
}

extension CallSummary {
    /// The entry for a run of calls with one person, newest first, shown as `participant`: the newest call's
    /// direction, video, outcome, date and length, and how many calls the run holds.
    ///
    /// The entry is identified by its oldest call, so it keeps its identifier as newer calls join the run.
    init(_ records: [CallRecord], participant: ParticipantSummary) {
        precondition(!records.isEmpty, "An entry stands for at least one call.")
        let newest = records[0]
        self.init(
            id: records[records.count - 1].id.uuidString,
            name: participant.name,
            image: participant.image,
            colorSeed: participant.colorSeed,
            direction: Direction(newest.direction),
            hasVideo: newest.hasVideo,
            outcome: newest.outcome,
            callCount: records.count,
            date: newest.startDate,
            duration: newest.duration
        )
    }
}
