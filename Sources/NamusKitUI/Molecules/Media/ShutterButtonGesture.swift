/// The rules of a shutter button's touch, from the moment a finger goes down until it lifts or the system takes it,
/// kept as a value so the tests drive it with the steps a touch takes: a tap takes a photo; a press held for the
/// tokens' hold time starts a video, which stops as the finger lifts; and while a video records, a tap stops it.
///
/// It tracks the touch apart from the recording, which the app's binding holds, so a recording the app stops itself,
/// such as at its longest, ends with no photo when the finger lifts. Pure value code: it writes nothing to the log.
struct ShutterButtonGesture: Equatable {
    /// What a touch, or an accessibility action, asks the button to do.
    enum Output: Hashable, Sendable {
        /// Take a photo.
        case photo
        /// Start a video.
        case videoStarted
        /// Stop the video.
        case videoStopped
    }

    /// Whether a finger is down, from the first change of a touch until it lifts or the system takes it.
    private(set) var isTouching = false
    /// How many touches have gone down: a new one restarts the wait for the hold.
    private(set) var pressCount = 0
    /// Whether this touch was held long enough to start a video.
    private(set) var isHeldIntoVideo = false

    /// A finger went down: the wait for the hold starts.
    mutating func pressed() -> [Output] {
        guard !isTouching else { return [] }
        isTouching = true
        isHeldIntoVideo = false
        pressCount += 1
        return []
    }

    /// The finger has stayed down for the hold time: a video starts, unless one already records.
    mutating func holdReached(isRecording: Bool) -> [Output] {
        guard isTouching, !isHeldIntoVideo, !isRecording else { return [] }
        isHeldIntoVideo = true
        return [.videoStarted]
    }

    /// The finger lifted: a recording stops, whether this touch started it or an earlier one did; a tap before the
    /// hold time takes a photo; a hold whose recording the app has already stopped does nothing more.
    mutating func released(isRecording: Bool) -> [Output] {
        guard isTouching else { return [] }
        isTouching = false
        defer { isHeldIntoVideo = false }
        if isRecording {
            return [.videoStopped]
        }
        return isHeldIntoVideo ? [] : [.photo]
    }

    /// The system took the touch without it lifting, as an alert, a call or Control Centre does: a recording this
    /// touch held stops, so nothing records without a finger; a tap takes no photo.
    mutating func touchCancelled(isRecording: Bool) -> [Output] {
        guard isTouching else { return [] }
        isTouching = false
        defer { isHeldIntoVideo = false }
        return isHeldIntoVideo && isRecording ? [.videoStopped] : []
    }

    /// What activating the button does, as VoiceOver's double tap, Voice Control or a keyboard does: a photo, or, while
    /// a video records, stop it.
    static func activation(isRecording: Bool) -> [Output] {
        isRecording ? [.videoStopped] : [.photo]
    }

    /// What the named action "Record video" does: start a video, which records until the button is activated again;
    /// nothing while one already records.
    static func recordAction(isRecording: Bool) -> [Output] {
        isRecording ? [] : [.videoStarted]
    }
}
