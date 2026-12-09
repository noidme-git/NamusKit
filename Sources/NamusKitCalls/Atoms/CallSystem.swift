import Foundation

/// The system's call screen, as a ``CallCenter`` drives it: CallKit on iOS (``CallKitSystem``), or none
/// (``InAppCallSystem``).
///
/// The center tells the system about its calls in two ways. A *report* says what happened elsewhere, such as a call
/// coming in or the other side hanging up. A *request* asks for what the person did in the app's own screens, such as
/// ending a call, so the system's screen shows the same. The system performs what the person does on its own screen,
/// and what it decides itself, such as holding a call for a phone call, as ``CallSystemAction``s, which it hands to
/// ``actionHandler``.
///
/// Every method is called on the main actor, in order. Implement this protocol for a call screen of your own, or a
/// fake in tests.
@MainActor
public protocol CallSystem: AnyObject, Sendable {
    /// Where the system hands what it performs. It returns whether the action was done; the system shows the
    /// action failed when it wasn't. The ``CallCenter`` sets it as it's made.
    var actionHandler: (@MainActor (CallSystemAction) -> Bool)? { get set }

    /// Shows a call that came in, ringing, and calls `completion` once the system says whether it does.
    ///
    /// This must start reporting before it returns, as iOS requires for a call a VoIP push brings. A call the
    /// system shows already, by its identifier, is left as it is and succeeds.
    ///
    /// - Parameters:
    ///   - call: The call, ringing.
    ///   - completion: Called on the main actor with success when the system rings the call or has it already, and
    ///     otherwise with why it didn't, such as ``CallError/filteredByFocus``.
    func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void)

    /// Reports a call only to end it at once, then calls `completion`: for a VoIP push that brings no call to ring.
    ///
    /// iOS requires every VoIP push to report a call, and stops waking an app that doesn't. The call is reported
    /// under an identifier of its own, so it can't end a call that's really ringing, and kept out of the system's
    /// recent calls where the system allows.
    func reportDiscardedCall(completion: @escaping @MainActor () -> Void)

    /// The other side answered this device's call, which is connecting.
    func reportConnecting(_ id: UUID)

    /// The call connected at `date`; the system's call timer counts from then.
    func reportConnected(_ id: UUID, at date: Date)

    /// The call ended for `reason`, other than by the person ending it here.
    func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date)

    /// The call's name or video changed; the system's screen shows the call as it is now.
    func reportUpdated(_ call: Call)

    /// Asks the system for what the person did in the app's own screens, so its screen shows the same.
    ///
    /// The request must reach the system before this returns, so requests reach it in the order they're made; the
    /// system may do it later. Nothing waits for `completion` but the caller who needs the answer: a report or a
    /// request made meanwhile goes to the system at once, such as the connection that lets the system's held Accept
    /// go.
    ///
    /// - Parameters:
    ///   - request: What to ask for. A ``CallSystemRequest/start(_:)`` is done once the system performs
    ///     ``CallSystemAction/start(_:)``.
    ///   - completion: Called on the main actor with success once the system has done it, and otherwise with why it
    ///     refused: ``CallError/busy`` when it holds as many calls as it allows, ``CallError/callNotFound`` when it
    ///     has no such call, and ``CallError/systemRefused(code:)`` for anything else, such as during an emergency
    ///     call.
    func request(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    )
}

/// What a ``CallCenter`` asks of the system's call screen, for what the person did in the app's own screens.
public enum CallSystemRequest: Sendable, Hashable {
    /// Start the call this device is making.
    case start(Call)
    /// Answer the call that rings here.
    case answer(UUID)
    /// End the call, or decline it.
    case end(UUID)
    /// Put the call on hold, or take it off.
    case setHeld(UUID, isOnHold: Bool)
    /// Mute or unmute the call.
    case setMuted(UUID, isMuted: Bool)

    /// The request's name, for logs.
    var logName: String {
        switch self {
        case .start: "start"
        case .answer: "answer"
        case .end: "end"
        case .setHeld(_, let isOnHold): isOnHold ? "hold" : "resume"
        case .setMuted(_, let isMuted): isMuted ? "mute" : "unmute"
        }
    }

    /// The call the request is about.
    var callID: UUID {
        switch self {
        case .start(let call): call.id
        case .answer(let id), .end(let id), .setHeld(let id, _), .setMuted(let id, _): id
        }
    }
}

/// What the system's call screen performs, from the person's taps there or its own decisions.
public enum CallSystemAction: Sendable, Hashable {
    /// The system started the call this device makes, as the app requested.
    case start(UUID)
    /// The person answered the call.
    case answer(UUID)
    /// The person ended or declined the call.
    case end(UUID)
    /// The call goes on hold, or comes off it: the person chose to, or the system held it for another call, such as
    /// a phone call.
    case setHeld(UUID, isOnHold: Bool)
    /// The person muted or unmuted the call.
    case setMuted(UUID, isMuted: Bool)
    /// The system activated the app's audio session: call audio can start.
    case activateAudio
    /// The system deactivated the app's audio session: call audio stops.
    case deactivateAudio
    /// The system's call service restarted and dropped every call.
    case reset
}

/// How the system's recent calls show a call that ended, as CallKit's end reasons do.
enum SystemEndReason: Sendable, Hashable {
    case remoteEnded
    case unanswered
    case failed
    case answeredElsewhere
    case declinedElsewhere

    /// How the system shows a call that ended for `reason`.
    ///
    /// A call turned away as busy, or silenced, shows as a call nobody answered, as a phone's do.
    init(_ reason: CallEndReason) {
        switch reason {
        case .hungUp, .declined, .remoteHungUp, .remoteDeclined, .remoteBusy: self = .remoteEnded
        case .busy, .unanswered, .silenced: self = .unanswered
        case .couldNotConnect, .connectionLost, .failed: self = .failed
        case .answeredElsewhere: self = .answeredElsewhere
        case .declinedElsewhere: self = .declinedElsewhere
        }
    }
}
