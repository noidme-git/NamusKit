import NamusKitCalls
import NamusKitUI

extension CallRecord {
    /// How the call ended, as its screen said it.
    public var ending: CallEnding {
        CallEnding(reason: endReason, direction: direction, duration: duration)
    }

    /// How the call went for the person viewing, in a calls list's words.
    public var outcome: CallSummary.Outcome {
        ending.outcome
    }
}
