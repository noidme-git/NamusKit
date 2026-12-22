import NamusKitCalls

// The names this kit's logs give NamusKitCalls' values: the names of cases, never a handle, a name or a date.

extension CallState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .idle: "idle"
        case .outgoingRinging: "outgoingRinging"
        case .incomingRinging: "incomingRinging"
        case .connecting: "connecting"
        case .connected: "connected"
        case .reconnecting: "reconnecting"
        case .held: "held"
        case .ended(let reason): "ended(\(reason.logName))"
        }
    }
}

extension CallEndReason {
    /// The reason's name, for logs.
    var logName: String {
        switch self {
        case .hungUp: "hungUp"
        case .declined: "declined"
        case .remoteHungUp: "remoteHungUp"
        case .remoteDeclined: "remoteDeclined"
        case .remoteBusy: "remoteBusy"
        case .busy: "busy"
        case .unanswered: "unanswered"
        case .silenced: "silenced"
        case .couldNotConnect: "couldNotConnect"
        case .connectionLost: "connectionLost"
        case .failed: "failed"
        case .answeredElsewhere: "answeredElsewhere"
        case .declinedElsewhere: "declinedElsewhere"
        }
    }
}

extension AudioOutput {
    /// The output's name, for logs: its kind, never a device's own name.
    var logName: String {
        switch self {
        case .receiver: "receiver"
        case .speaker: "speaker"
        case .headphones: "headphones"
        case .bluetooth: "bluetooth"
        case .car: "car"
        }
    }
}

extension CameraPosition {
    /// The position's name, for logs.
    var logName: String {
        switch self {
        case .front: "front"
        case .back: "back"
        }
    }
}

extension Call.Direction {
    /// The direction's name, for logs.
    var logName: String {
        switch self {
        case .outgoing: "outgoing"
        case .incoming: "incoming"
        }
    }
}
