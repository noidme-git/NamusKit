/// Where a call stands, from before it starts until it ends.
///
/// ```
/// idle ─ dialed ──▶ outgoingRinging ─ remoteAnswered ─┐
///  └─── received ─▶ incomingRinging ─ answered ───────┴▶ connecting ─ connected ─▶ connected ◀─┐
///                                                                                  │ connectionLost
///                                                                                  ▼            │
///                                                                             reconnecting ─────┘
/// ```
///
/// A call that's connecting, connected or reconnecting can be put on hold and resumed, and any call that isn't idle
/// can end. A call whose media comes through while it rings goes straight to connected as it's answered.
/// ``CallStateMachine`` holds the rules.
public enum CallState: Sendable, Hashable {
    /// Not started yet.
    case idle
    /// A call this device makes, ringing at the other end or on its way there.
    case outgoingRinging
    /// A call to this device, ringing here.
    case incomingRinging
    /// Answered, and setting up its media.
    case connecting
    /// Through: both sides hear each other.
    case connected
    /// Through once, then lost its connection, and getting it back.
    case reconnecting
    /// On hold: silent both ways until it's resumed.
    case held
    /// Over, for the reason given. A call that ended stays ended.
    case ended(CallEndReason)

    /// Whether the call has started and hasn't ended.
    public var isLive: Bool {
        switch self {
        case .idle, .ended: false
        default: true
        }
    }

    /// Whether the call is ringing, either way.
    public var isRinging: Bool {
        self == .outgoingRinging || self == .incomingRinging
    }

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

/// Why a call ended.
public enum CallEndReason: Sendable, Hashable, CaseIterable {
    /// The person on this device hung up, or cancelled a call they were making.
    case hungUp
    /// The person on this device declined a call that was ringing here.
    case declined
    /// The other side hung up, or cancelled a call that was ringing here.
    case remoteHungUp
    /// The other side declined this device's call.
    case remoteDeclined
    /// The other side was busy in another call.
    case remoteBusy
    /// This device was busy: the call came in during another one, and the ``CallCenter/Policy`` turned it away.
    case busy
    /// Nobody answered before the ring timed out.
    case unanswered
    /// The system didn't ring the call: a Focus, the person's block list, or another of its rules kept it silent.
    case silenced
    /// The call was answered but didn't connect in time.
    case couldNotConnect
    /// The call lost its connection and didn't get it back in time.
    case connectionLost
    /// Something failed: the media, the signalling, or the system's call service.
    case failed
    /// The person answered the call on another of their devices.
    case answeredElsewhere
    /// The person declined the call on another of their devices.
    case declinedElsewhere

    /// Whether the call ended on this device: by the person, a time limit, a failure or the policy, rather than by
    /// word from the other side or from the person's other devices.
    ///
    /// The other side hasn't heard of an end that's local: send it the matching signal. An end that isn't local came
    /// from a signal already, and sending one back would echo it.
    public var isLocal: Bool {
        switch self {
        case .hungUp, .declined, .busy, .unanswered, .silenced, .couldNotConnect, .connectionLost, .failed: true
        case .remoteHungUp, .remoteDeclined, .remoteBusy, .answeredElsewhere, .declinedElsewhere: false
        }
    }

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

/// Something that happened to a call, which moves it from one ``CallState`` to the next.
public enum CallEvent: Sendable, Hashable {
    /// This device started a call: idle to outgoing ringing.
    case dialed
    /// A call came in: idle to incoming ringing.
    case received
    /// The person on this device answered a call ringing here: incoming ringing to connecting, or straight to
    /// connected when its media came through while it rang.
    case answered
    /// The other side answered this device's call: outgoing ringing to connecting, or straight to connected when its
    /// media came through while it rang.
    case remoteAnswered
    /// The media is through: connecting or reconnecting to connected. A call that's ringing stays ringing, and
    /// connects as it's answered; a call on hold stays on hold, and is connected when it's resumed.
    case connected
    /// The media dropped: connected to reconnecting. A call on hold stays on hold, and is reconnecting when it's
    /// resumed; a call that's ringing stays ringing, and connects as it's answered only once its media is back.
    case connectionLost
    /// The call was put on hold: connecting, connected or reconnecting to held.
    case held
    /// The call came off hold, back to where it stood: connecting, connected or reconnecting.
    case resumed
    /// The call ended: any live state to ended.
    case ended(CallEndReason)

    /// The event's name, for logs.
    var logName: String {
        switch self {
        case .dialed: "dialed"
        case .received: "received"
        case .answered: "answered"
        case .remoteAnswered: "remoteAnswered"
        case .connected: "connected"
        case .connectionLost: "connectionLost"
        case .held: "held"
        case .resumed: "resumed"
        case .ended(let reason): "ended(\(reason.logName))"
        }
    }
}

/// The rules for how a call moves from state to state.
///
/// A machine starts ``CallState/idle`` and takes ``CallEvent``s one at a time. An event the call's state doesn't
/// allow, such as answering a call that's connected, or anything after it ended, is refused and changes nothing.
///
/// ```swift
/// var machine = CallStateMachine()
/// try machine.apply(.received)       // incomingRinging
/// try machine.apply(.answered)       // connecting
/// try machine.apply(.held)           // held
/// try machine.apply(.connected)      // still held: the media came through meanwhile
/// try machine.apply(.resumed)        // connected
/// ```
///
/// The machine keeps what the media last did while the call can't show it yet. A call on hold remembers where it
/// stood: resuming it takes it to connected or reconnecting, as the media last was. A call whose media came through
/// while it rang, as it does when an app connects before the call is answered, stays ringing and is connected as
/// it's answered, without connecting first.
public struct CallStateMachine: Sendable, Hashable {
    /// Where the call stands now.
    public private(set) var state: CallState
    /// Where a call on hold goes back to when it's resumed; nil while it isn't held.
    private var stateAfterHold: CallState?
    /// Whether the media came through while the call rang, so answering it connects it.
    private var isConnectedWhileRinging = false

    /// Creates a machine for a call that hasn't started.
    public init() {
        state = .idle
    }

    /// Whether the call's state allows `event` now.
    public func canApply(_ event: CallEvent) -> Bool {
        applying(event) != nil
    }

    /// Moves the call on by `event`.
    ///
    /// - Throws: ``CallError/invalidTransition(from:event:)`` when the call's state doesn't allow `event`; the
    ///   state stays as it was.
    public mutating func apply(_ event: CallEvent) throws(CallError) {
        guard let next = applying(event) else {
            throw .invalidTransition(from: state, event: event)
        }
        self = next
    }

    /// The machine after `event`; nil when the call's state doesn't allow it.
    private func applying(_ event: CallEvent) -> CallStateMachine? {
        if case .ended(let reason) = event {
            return state.isLive ? CallStateMachine(state: .ended(reason)) : nil
        }
        switch state {
        case .incomingRinging, .outgoingRinging: return applyingWhileRinging(event)
        case .held: return applyingWhileHeld(event)
        default: break
        }
        switch (state, event) {
        case (.idle, .dialed): return CallStateMachine(state: .outgoingRinging)
        case (.idle, .received): return CallStateMachine(state: .incomingRinging)
        case (.connecting, .connected), (.reconnecting, .connected): return CallStateMachine(state: .connected)
        case (.connected, .connectionLost): return CallStateMachine(state: .reconnecting)
        case (.connecting, .held), (.connected, .held), (.reconnecting, .held):
            return CallStateMachine(state: .held, stateAfterHold: state)
        default: return nil
        }
    }

    /// The rules for a call that rings, either way: media that comes through waits for the answer.
    private func applyingWhileRinging(_ event: CallEvent) -> CallStateMachine? {
        switch (state, event) {
        case (.incomingRinging, .answered), (.outgoingRinging, .remoteAnswered):
            return CallStateMachine(state: isConnectedWhileRinging ? .connected : .connecting)
        case (_, .connected):
            return CallStateMachine(state: state, isConnectedWhileRinging: true)
        case (_, .connectionLost) where isConnectedWhileRinging:
            // The media dropped again: answering the call connects it only once it's back.
            return CallStateMachine(state: state)
        default:
            return nil
        }
    }

    /// The rules for a call on hold: it follows the media, and resumes where the media last was.
    private func applyingWhileHeld(_ event: CallEvent) -> CallStateMachine? {
        switch event {
        case .connected:
            return CallStateMachine(state: .held, stateAfterHold: .connected)
        case .connectionLost:
            // A call that was still connecting when it was held has no connection to lose yet.
            guard stateAfterHold != .connecting else { return nil }
            return CallStateMachine(state: .held, stateAfterHold: .reconnecting)
        case .resumed:
            return CallStateMachine(state: stateAfterHold ?? .connected)
        default:
            return nil
        }
    }

    private init(state: CallState, stateAfterHold: CallState? = nil, isConnectedWhileRinging: Bool = false) {
        self.state = state
        self.stateAfterHold = stateAfterHold
        self.isConnectedWhileRinging = isConnectedWhileRinging
    }
}
