/// A kind of media a peer connection carries in a track.
public enum MediaKind: Sendable, Hashable, CaseIterable {
    /// Sound: a microphone and what's played.
    case audio
    /// Pictures: a camera or a screen.
    case video
}

extension MediaKind {
    /// "audio" or "video", for logs.
    var logName: String {
        self == .audio ? "audio" : "video"
    }
}
