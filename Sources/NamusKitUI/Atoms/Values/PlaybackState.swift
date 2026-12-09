/// Where a clip's player is: a voice clip, a song, a video or an update.
///
/// The app's player reports it; the kit's controls show it. Playing and its position stay with the app, which
/// passes the position on its own.
///
/// ```swift
/// let state: PlaybackState = player.isPlaying ? .playing : .paused
/// ```
public enum PlaybackState: Sendable, Hashable, CaseIterable {
    /// Not started.
    case idle
    /// Getting ready: loading or buffering.
    case loading
    /// Playing now.
    case playing
    /// Stopped part-way, to go on from there.
    case paused
    /// Played to the end.
    case ended
    /// It couldn't be played; the person can try again.
    case failed
}
