import NamusKitCore

/// What went wrong with a peer connection, its descriptions or candidates, or the audio session of a call.
public enum RTCError: Error, Sendable, Hashable {
    /// The connection is closed: nothing more can be done with it.
    case connectionClosed
    /// The WebRTC engine refused the operation, with its own error code.
    case engineFailed(code: Int)
    /// A session description is malformed, too large, or not one the connection takes in its present state.
    case invalidDescription
    /// A candidate line is malformed or too long, or carries more than one line.
    case invalidCandidate
    /// The data channel with that label isn't open.
    case dataChannelNotOpen
    /// No session is kept for that call.
    case sessionNotFound
    /// The call isn't accepted yet: a callee's session sends nothing about this device before it is.
    case notAccepted
    /// The system's audio session refused, with its error code.
    case audioSessionFailed(code: Int)
    /// No device of the kind asked for can carry the call's sound, as when headphones were unplugged a moment before.
    case audioPortUnavailable
}

extension RTCError: LoggableError {
    /// The case and the codes that are safe to log.
    public var logDescription: String {
        switch self {
        case .connectionClosed: "RTCError.connectionClosed"
        case .engineFailed(let code): "RTCError.engineFailed \(code)"
        case .invalidDescription: "RTCError.invalidDescription"
        case .invalidCandidate: "RTCError.invalidCandidate"
        case .dataChannelNotOpen: "RTCError.dataChannelNotOpen"
        case .sessionNotFound: "RTCError.sessionNotFound"
        case .notAccepted: "RTCError.notAccepted"
        case .audioSessionFailed(let code): "RTCError.audioSessionFailed \(code)"
        case .audioPortUnavailable: "RTCError.audioPortUnavailable"
        }
    }
}
