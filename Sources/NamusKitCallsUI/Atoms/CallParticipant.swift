import NamusKitCalls
import NamusKitUI

/// Someone else on a call, as its screen shows them: who they are, whether they've joined, and what their microphone
/// and camera are doing.
///
/// A ``CallScreenModel`` lists the people on the shown call in ``CallScreenModel/participants``: first the person the
/// call is with, then anyone added, in the order they were. Their names come from the ``ParticipantDirectory``; what
/// their media does comes from the app, through ``CallScreenModel/reportParticipant(_:for:in:)``.
///
/// Mark someone who isn't ``isKnown``, and show their ``claimedName``, if any, as their own, never as their name: see
/// ``ParticipantSummary``.
public struct CallParticipant: Sendable, Hashable, Identifiable {
    /// What someone's video is doing.
    public enum Video: Sendable, Hashable, CaseIterable {
        /// Their camera is off: the screen shows their avatar.
        case off
        /// Their video comes through, live.
        case live
        /// Their camera is on, but their video is paused, such as while the connection is weak.
        case paused
    }

    /// Something that happened to someone on a call, as the app's media or signalling tells it.
    public enum Change: Sendable, Hashable {
        /// They joined the call. Someone who joined without being added here, such as someone another person on the
        /// call added, joins the list.
        case joined
        /// They left the call, which goes on without them.
        case left
        /// They muted or unmuted their microphone.
        case muted(Bool)
        /// Their video turned on, off, or paused.
        case video(Video)
        /// They started or stopped speaking.
        case speaking(Bool)
    }

    /// The handle their calls carry. The kit's logs write it only redacted.
    public let id: CallHandle
    /// The name to show, as it is: never a name a caller gave. The kit's logs never write it.
    public var name: String
    /// Their picture; nil to show initials.
    public var image: ImageReference?
    /// What picks their avatar's colour. The kit's logs never write it.
    public var colorSeed: String
    /// Whether the app's ``ParticipantDirectory`` knows them.
    public var isKnown: Bool
    /// The name someone the app doesn't know gave their call, for the screen to show marked as theirs; nil for
    /// someone it knows, or a call without one. The kit's logs never write it.
    public var claimedName: String?
    /// Whether they've joined: the person a call is with once it's through, and someone added once they've said so.
    public var isJoined: Bool
    /// Whether their microphone is muted.
    public var isMuted: Bool
    /// What their video is doing.
    public var video: Video
    /// Whether they're speaking now.
    public var isSpeaking: Bool

    /// Creates a participant, for previews and tests: a model makes its own.
    ///
    /// - Parameters:
    ///   - id: The handle their calls carry.
    ///   - summary: How to show them.
    ///   - isJoined: Whether they've joined; true by default.
    ///   - isMuted: Whether their microphone is muted; false by default.
    ///   - video: What their video is doing; off by default.
    ///   - isSpeaking: Whether they're speaking; false by default.
    public init(
        id: CallHandle,
        summary: ParticipantSummary,
        isJoined: Bool = true,
        isMuted: Bool = false,
        video: Video = .off,
        isSpeaking: Bool = false
    ) {
        self.id = id
        name = summary.name
        image = summary.image
        colorSeed = summary.colorSeed
        isKnown = summary.isKnown
        claimedName = summary.claimedName
        self.isJoined = isJoined
        self.isMuted = isMuted
        self.video = video
        self.isSpeaking = isSpeaking
    }
}

extension CallParticipant.Video {
    /// The video's name, for logs.
    var logName: String {
        switch self {
        case .off: "off"
        case .live: "live"
        case .paused: "paused"
        }
    }
}

extension CallParticipant.Change {
    /// The change's name, for logs.
    var logName: String {
        switch self {
        case .joined: "joined"
        case .left: "left"
        case .muted(let isMuted): isMuted ? "muted" : "unmuted"
        case .video(let video): "video \(video.logName)"
        case .speaking(let isSpeaking): isSpeaking ? "speaking" : "quiet"
        }
    }
}
