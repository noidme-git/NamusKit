/// The kind of a media track a peer connection carries, in WebRTC's own term: audio or video.
public enum TrackKind: Sendable, Hashable, CaseIterable {
    /// Sound: a microphone and what's played.
    case audio
    /// Pictures: a camera or a screen.
    case video
}

extension TrackKind {
    /// "audio" or "video", for logs.
    var logName: String {
        self == .audio ? "audio" : "video"
    }
}
