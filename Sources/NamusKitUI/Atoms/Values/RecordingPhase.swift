import Foundation

/// Where a voice recording is, as a ``RecordingBar`` shows it: running under a finger, running on its own, or on hold.
///
/// The app's recorder keeps the time and says which phase it's in; the bar shows it. While a recording runs, `since`
/// is the moment it would have begun had it never paused: after a pause the app moves it later by the pause's length,
/// so the bar counts on from the length already recorded.
///
/// ```swift
/// let phase: RecordingPhase = switch recorder.state {
/// case .holding: .held(since: recorder.start)
/// case .locked: .locked(since: recorder.start)
/// case .paused: .paused(length: recorder.length)
/// }
/// ```
///
/// Pure value code: it writes nothing to the log. The bar writes only the phase's name, and a band of the length.
public enum RecordingPhase: Sendable, Hashable {
    /// A finger holds the composer's send button, and the recording runs since `since`.
    case held(since: Date)
    /// The recording runs without the finger, since `since`.
    case locked(since: Date)
    /// The recording is on hold, with `length` recorded so far, to play back, go on with or send.
    case paused(length: Duration)
}
