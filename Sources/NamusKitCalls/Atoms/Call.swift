import Foundation

/// One call, as a ``CallCenter`` keeps it: who it's with, which way it goes, and where it stands.
///
/// A call is a value: the center hands out copies, through ``CallCenter/calls`` and ``CallCenter/updates()``, and
/// changing a copy changes nothing in the center.
public struct Call: Identifiable, Sendable, Hashable {
    /// Which way a call goes.
    public enum Direction: Sendable, Hashable {
        /// Made from this device.
        case outgoing
        /// Made to this device.
        case incoming
    }

    /// The call's identifier, the same on the system's call screen and, for an incoming call, in the push or
    /// signal that brought it.
    public let id: UUID
    /// Which way the call goes.
    public let direction: Direction
    /// Who the call is with, as the system's call screen and its recent calls know them.
    public var handle: CallHandle
    /// The name the call screen shows, or nil to show the handle.
    public var displayName: String?
    /// Whether the call is a video call.
    public var hasVideo: Bool
    /// Where the call stands.
    public var state: CallState
    /// Whether this device's microphone is muted.
    public var isMuted: Bool
    /// When the call first connected, or nil until it has. A call that reconnects keeps the first date, so its
    /// duration counts from there.
    public var connectedDate: Date?
    /// When the call ended, or nil while it's live.
    public var endedDate: Date?

    /// Creates a call.
    ///
    /// The center makes the calls it keeps; make one yourself for previews and tests.
    public init(
        id: UUID = UUID(),
        direction: Direction,
        handle: CallHandle,
        displayName: String? = nil,
        hasVideo: Bool = false,
        state: CallState = .idle,
        isMuted: Bool = false,
        connectedDate: Date? = nil,
        endedDate: Date? = nil
    ) {
        self.id = id
        self.direction = direction
        self.handle = handle
        self.displayName = displayName
        self.hasVideo = hasVideo
        self.state = state
        self.isMuted = isMuted
        self.connectedDate = connectedDate
        self.endedDate = endedDate
    }

    /// A call that came in, in `state`.
    init(_ incoming: IncomingCall, state: CallState) {
        self.init(
            id: incoming.id,
            direction: .incoming,
            handle: incoming.handle,
            displayName: incoming.displayName,
            hasVideo: incoming.hasVideo,
            state: state
        )
    }
}

/// Who a call is with, as the system's call screen and its recent calls know them.
///
/// The system keeps the handle in its recent calls, which can sync to the person's other devices. Unless the app
/// means to show phone numbers or email addresses there, use an opaque ``Kind/generic`` value that only the app can
/// map back to a person, never a name or a key.
public struct CallHandle: Sendable, Hashable {
    /// What kind of value a handle holds.
    public enum Kind: Sendable, Hashable {
        /// A value only the app understands, such as an opaque contact identifier.
        case generic
        /// A phone number.
        case phoneNumber
        /// An email address.
        case emailAddress
    }

    /// What kind of value ``value`` is.
    public var kind: Kind
    /// The handle's value.
    public var value: String

    /// Creates a handle.
    public init(_ value: String, kind: Kind = .generic) {
        self.kind = kind
        self.value = value
    }
}

/// A call that came in, as a VoIP push or the app's own signalling carries it: what the center needs to ring it.
public struct IncomingCall: Sendable, Hashable {
    /// The call's identifier, which both devices use for it. A second push or signal with the same identifier is
    /// the same call.
    public var id: UUID
    /// Who is calling.
    public var handle: CallHandle
    /// The name the call screen shows, or nil to show the handle.
    public var displayName: String?
    /// Whether the caller wants video.
    public var hasVideo: Bool

    /// Creates an incoming call.
    public init(id: UUID, handle: CallHandle, displayName: String? = nil, hasVideo: Bool = false) {
        self.id = id
        self.handle = handle
        self.displayName = displayName
        self.hasVideo = hasVideo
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
