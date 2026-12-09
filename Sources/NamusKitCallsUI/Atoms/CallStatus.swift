import Foundation
import NamusKitCalls
import SwiftUI

/// What a call screen says about a call under the person's name: where the call stands, in the screen's words.
///
/// A ``CallScreenModel`` keeps the shown call's status in ``CallScreenModel/status``, and a waiting call's in
/// ``WaitingCall/status``. A call that's through shows its running time instead of words: its ``text`` is nil, and
/// ``connectedDate`` says when to count from.
///
/// ```swift
/// if let since = status.connectedDate {
///     Text(timerInterval: since...Date.distantFuture, countsDown: false)
/// } else if let text = status.text {
///     text
/// }
/// ```
public enum CallStatus: Sendable, Hashable {
    /// This device's call is on its way, and the other side hasn't said it rings yet.
    case calling
    /// This device's call rings at the other end.
    case ringing
    /// A call to this device rings here, as a video call or a voice call.
    case incoming(hasVideo: Bool)
    /// Answered, and setting up its media.
    case connecting
    /// Answered, and still setting up its media after the ``CallPresentationPolicy/stillConnectingAfter`` wait.
    case stillConnecting
    /// Through since the date: the screen shows the time running from it.
    case connected(since: Date)
    /// Through once, then lost its connection, and getting it back.
    case reconnecting
    /// On hold: silent both ways until it's resumed.
    case onHold
    /// Over, as the ending says.
    case ended(CallEnding)

    /// The words the screen shows: "Calling…", "Ringing…", "Incoming video call", "Reconnecting…", an ending's
    /// words; nil for a call that's through, whose running time shows instead.
    public var text: Text? {
        switch self {
        case .calling: Words.calling
        case .ringing: Words.ringing
        case .incoming(let hasVideo): hasVideo ? Words.incomingVideoCall : Words.incomingVoiceCall
        case .connecting: Words.connecting
        case .stillConnecting: Words.stillConnecting
        case .connected: nil
        case .reconnecting: Words.reconnecting
        case .onHold: Words.onHold
        case .ended(let ending): ending.text
        }
    }

    /// When a call that's through first connected, which its running time counts from; nil in every other status.
    public var connectedDate: Date? {
        guard case .connected(let since) = self else { return nil }
        return since
    }

    /// The status of `call` as the screen shows it.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - isRingingRemotely: Whether the other side said this device's call rings there.
    ///   - isStillConnecting: Whether the call has been connecting longer than the screen's patience.
    ///   - now: The date a connected call without a connected date counts from.
    init(_ call: Call, isRingingRemotely: Bool, isStillConnecting: Bool, now: Date) {
        switch call.state {
        case .idle: self = .calling
        case .outgoingRinging: self = isRingingRemotely ? .ringing : .calling
        case .incomingRinging: self = .incoming(hasVideo: call.hasVideo)
        case .connecting: self = isStillConnecting ? .stillConnecting : .connecting
        case .connected: self = .connected(since: call.connectedDate ?? now)
        case .reconnecting: self = .reconnecting
        case .held: self = .onHold
        case .ended(let reason):
            self = .ended(CallEnding(
                reason: reason,
                direction: call.direction,
                duration: CallEnding.duration(of: call)
            ))
        }
    }

    /// The status's name, for logs: never a date or a duration.
    var logName: String {
        switch self {
        case .calling: "calling"
        case .ringing: "ringing"
        case .incoming(let hasVideo): hasVideo ? "incoming video" : "incoming voice"
        case .connecting: "connecting"
        case .stillConnecting: "still connecting"
        case .connected: "connected"
        case .reconnecting: "reconnecting"
        case .onHold: "on hold"
        case .ended(let ending): "ended (\(ending.reason.logName))"
        }
    }
}
