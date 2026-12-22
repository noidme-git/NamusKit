import Foundation
import NamusKitCore

/// What went wrong with a call.
public enum CallError: Error, Sendable, Hashable {
    /// No live call has that identifier.
    case callNotFound
    /// The call has ended already: what came is a late copy of it.
    case callEnded
    /// A call with that identifier is live, or ended lately: a new call needs an identifier of its own.
    case callAlreadyExists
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
    /// The app's media doesn't do what was asked, such as turning on the camera in an app without video.
    case unsupported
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
        case .callAlreadyExists: "CallError.callAlreadyExists"
        case .busy: "CallError.busy"
        case .filteredByFocus: "CallError.filteredByFocus"
        case .filteredByBlockList: "CallError.filteredByBlockList"
        case .unsupported: "CallError.unsupported"
        }
    }
}

extension CallError {
    /// What the system's answer to reporting an incoming call means, or nil for no error.
    ///
    /// Only an error in `domain`, the system's domain for incoming call errors, is read by its code: a report of a
    /// call the system shows already succeeds, as it leaves the call as it is. An error from anywhere else is a
    /// refusal with its code.
    static func reportingIncomingCall(failedWith error: NSError?, domain: String) -> CallError? {
        guard let error else { return nil }
        guard error.domain == domain else { return .systemRefused(code: error.code) }
        switch error.code {
        case 2: return nil // A call with that identifier is on the system's screen already.
        case 3: return .filteredByFocus
        case 4: return .filteredByBlockList
        default: return .systemRefused(code: error.code)
        }
    }

    /// What the system's refusal of a request means.
    ///
    /// Only an error in `domain`, the system's domain for request transaction errors, is read by its code. An error
    /// from anywhere else is a refusal with its code.
    static func request(failedWith error: NSError, domain: String) -> CallError {
        guard error.domain == domain else { return .systemRefused(code: error.code) }
        switch error.code {
        case 4: return .callNotFound // The system has no call with that identifier.
        case 7: return .busy // The system holds as many calls as the app allows.
        default: return .systemRefused(code: error.code)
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
