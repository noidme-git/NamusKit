import NamusKitCore

/// What went wrong with a call.
public enum CallError: Error, Sendable, Hashable {
    /// No live call has that identifier.
    case callNotFound
    /// The call has ended already: what came is a late copy of it.
    case callEnded
    /// Another call is under way, and the ``CallCenter/Policy`` doesn't allow one more now.
    case busy
    /// The call's state doesn't allow the event, such as answering a call that's connected.
    case invalidTransition(from: CallState, event: CallEvent)
    /// A Focus, such as Do Not Disturb or Sleep, kept the system from ringing the call.
    case filteredByFocus
    /// The person blocked the caller, and the system didn't ring the call.
    case filteredByBlockList
    /// The system's call service refused, with its error code.
    case systemRefused(code: Int)
}

extension CallError: LoggableError {
    /// The case and the details that are safe to log: the states for an invalid transition, the system's code.
    public var logDescription: String {
        switch self {
        case .invalidTransition(let state, let event):
            "CallError.invalidTransition \(state.logName) \(event.logName)"
        case .systemRefused(let code):
            "CallError.systemRefused \(code)"
        case .callNotFound: "CallError.callNotFound"
        case .callEnded: "CallError.callEnded"
        case .busy: "CallError.busy"
        case .filteredByFocus: "CallError.filteredByFocus"
        case .filteredByBlockList: "CallError.filteredByBlockList"
        }
    }
}

extension CallError {
    /// What the system's answer to reporting an incoming call means, from the error code it gave
    /// (CallKit's incoming call error codes), or nil for no error.
    ///
    /// A report of a call the system shows already succeeds: it leaves the call as it is.
    static func reportingIncomingCall(failedWith code: Int?) -> CallError? {
        switch code {
        case nil, 2: nil // 2: a call with that identifier is on the system's screen already.
        case 3: .filteredByFocus
        case 4: .filteredByBlockList
        case let code?: .systemRefused(code: code)
        }
    }

    /// What the system's refusal of a request means, from the error code it gave (CallKit's transaction error
    /// codes).
    static func request(failedWith code: Int) -> CallError {
        switch code {
        case 4: .callNotFound // The system has no call with that identifier.
        case 7: .busy // The system holds as many calls as the app allows.
        default: .systemRefused(code: code)
        }
    }

    /// The reason a call ends with when the system won't ring it.
    var endReasonForUnshownCall: CallEndReason {
        switch self {
        case .filteredByFocus, .filteredByBlockList: .silenced
        default: .failed
        }
    }
}
