import Foundation
import NamusKitCalls
import NamusKitUI
import SwiftUI

/// How a call ended, as its screen says it: why, which way it went, and how long it was through.
///
/// A ``CallScreenModel`` shows it in ``CallStatus/ended(_:)`` while the call's end screen shows, and each of the
/// history's NamusKitCalls `CallRecord`s gives one as its `ending`. The ``text`` says what happened in the person's
/// words: "Call ended · 4:32" for a call they talked on, "No answer" for one the other side didn't take.
///
/// ```swift
/// CallEnding(reason: .remoteDeclined, direction: .outgoing).text  // "Call declined"
/// ```
public struct CallEnding: Sendable, Hashable {
    /// Why the call ended.
    public var reason: CallEndReason
    /// Which way the call went.
    public var direction: Call.Direction
    /// How long the call was through, or nil for one that never connected.
    public var duration: Duration?

    /// Creates an ending.
    ///
    /// - Parameters:
    ///   - reason: Why the call ended.
    ///   - direction: Which way the call went.
    ///   - duration: How long it was through; nil, the default, for a call that never connected. A negative one counts
    ///     as zero.
    public init(reason: CallEndReason, direction: Call.Direction, duration: Duration? = nil) {
        self.reason = reason
        self.direction = direction
        self.duration = duration.map { max($0, .zero) }
    }

    /// The ending of a call that ended, or nil for one that hasn't.
    ///
    /// Its duration runs from the call's connected date to its ended date: a call that connected but has no ended
    /// date counts as through for no time at all.
    public init?(_ call: Call) {
        guard case .ended(let reason) = call.state else { return nil }
        self.init(reason: reason, direction: call.direction, duration: Self.duration(of: call))
    }

    /// Whether the call was through before it ended.
    public var wasConnected: Bool {
        duration != nil
    }

    /// How the call went for the person viewing, in the words of a calls list (see `CallSummary`).
    public var outcome: CallSummary.Outcome {
        CallSummary.Outcome(endReason: reason, direction: direction, wasConnected: wasConnected)
    }

    /// What the screen says happened: "Call ended · 4:32", "Call declined", "No answer", "Missed call",
    /// "On another call", "Couldn't connect", "Call dropped" and the like.
    public var text: Text {
        if wasConnected {
            switch reason {
            case .connectionLost, .failed, .couldNotConnect:
                return Words.callDropped
            default:
                guard let duration, duration > .zero else { return Words.callEnded }
                return Words.callEnded(lasting: duration)
            }
        }
        switch reason {
        case .hungUp: return Words.callEnded
        case .declined, .remoteDeclined: return Words.callDeclined
        case .remoteBusy: return Words.onAnotherCall
        case .busy, .silenced: return Words.missedCall
        case .unanswered, .remoteHungUp: return direction == .incoming ? Words.missedCall : Words.noAnswer
        case .couldNotConnect, .connectionLost: return Words.couldNotConnect
        case .failed: return Words.callFailed
        case .answeredElsewhere: return Words.answeredElsewhere
        case .declinedElsewhere: return Words.declinedElsewhere
        }
    }

    /// Whether the end screen goes by itself after a moment: a hang-up, or a call to this device that didn't happen.
    ///
    /// An ending that says why the person's own call didn't happen (declined, no answer, busy), and any call that
    /// failed or dropped, stays until the person closes it or calls again.
    var closesByItself: Bool {
        if reason == .couldNotConnect || reason == .failed {
            return false
        }
        if wasConnected {
            return reason != .connectionLost
        }
        return direction == .incoming || reason == .hungUp
    }

    /// The time from the call's connected date to its ended date; nil for a call that never connected.
    static func duration(of call: Call) -> Duration? {
        guard let connectedDate = call.connectedDate else { return nil }
        guard let endedDate = call.endedDate else { return .zero }
        return .seconds(max(endedDate.timeIntervalSince(connectedDate), 0))
    }
}
