/// The kit's long press: how long a press lasts before it counts as a hold, for the controls that tell a tap from a
/// hold, such as a shutter's photo from its video, or a send button's send from its send later.
///
/// One value, so every such control holds alike: each one's tokens default to it, and an app changes it there, for one
/// part of the app or all of it (``ShutterButtonTokens/holdDuration``, ``SendButtonTokens/scheduleHold``). A press too
/// short to be a hold is a tap, so a voice message shorter than it is too short to keep
/// (``SendButtonTokens/shortestRecording``). A hold that confirms something hard to undo takes a longer duration of its
/// own (`holdAction(duration:progress:label:perform:)`). Pure value code: it writes nothing to the log.
///
/// - Used by: ``ShutterButton`` and ``SendButton``, through their tokens, and ``StoryViewer``, whose hold only pauses.
enum LongPress {
    /// How long a press lasts before it's a hold: half a second, as the system's long press.
    static let duration = Duration.milliseconds(500)
}
