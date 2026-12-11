import Foundation
import NamusKitCore
import Observation

/// A shutter button's touch, from the moment a finger goes down until it lifts or the system takes it, and the wait
/// for the hold on the view's clock: the view hands it each step of the touch and does what it returns, and the tests
/// drive the same steps on a test clock. A tap takes a photo; a press held for the tokens' hold time starts a video,
/// which stops as the finger lifts; and while a video records, a tap stops it.
///
/// It tracks the touch apart from the recording, which the app's binding holds, so a recording the app stops itself,
/// such as at its longest, ends with no photo when the finger lifts. SwiftUI may tell that the touch ended before it
/// tells that the finger lifted: a lift told after the end is still this touch's, so a tap takes its photo whichever
/// comes first, while a touch the system took, which no lift follows, takes none. It writes nothing to the log: the
/// view writes what it does.
@MainActor
@Observable
final class ShutterButtonGesture {
    /// What a touch, or an accessibility action, asks the button to do.
    enum Output: Hashable, Sendable {
        /// Take a photo.
        case photo
        /// Start a video.
        case videoStarted
        /// Stop the video.
        case videoStopped
    }

    /// Whether a finger is down, from the first change of a touch until it lifts or the system takes it: the button
    /// shows itself pressed while it is.
    private(set) var isTouching = false
    /// How many touches have gone down: a new one restarts the wait for the hold.
    private(set) var pressCount = 0
    /// Whether this touch was held long enough to start a video.
    @ObservationIgnored private var isHeldIntoVideo = false
    /// Whether this touch ended before its lift was told, so a lift told next is still this touch's.
    @ObservationIgnored private var awaitsLift = false

    /// A finger went down: the wait for the hold starts.
    func pressed() -> [Output] {
        guard !isTouching else { return [] }
        isTouching = true
        isHeldIntoVideo = false
        awaitsLift = false
        pressCount += 1
        return []
    }

    /// Waits `seconds`, the hold time, on `stopwatch` for the touch under way, then asks for what a hold does, with
    /// whether a video records then, as `isRecording` says: a video, unless the touch ended first, a newer touch went
    /// down, or the wait was cancelled, as the view going does, which ask for nothing.
    func waitForHold(_ seconds: TimeInterval, stopwatch: Stopwatch, isRecording: () -> Bool) async -> [Output] {
        guard isTouching else { return [] }
        let press = pressCount
        do {
            try await stopwatch.sleep(for: .seconds(seconds))
        } catch {
            return []
        }
        guard press == pressCount else { return [] }
        return holdReached(isRecording: isRecording())
    }

    /// The finger has stayed down for the hold time: a video starts, unless one already records.
    func holdReached(isRecording: Bool) -> [Output] {
        guard isTouching, !isHeldIntoVideo, !isRecording else { return [] }
        isHeldIntoVideo = true
        return [.videoStarted]
    }

    /// The finger lifted: a recording stops, whether this touch started it or an earlier one did; a tap before the
    /// hold time takes a photo; a hold whose recording the app has already stopped, or whose end already stopped it,
    /// does nothing more.
    func released(isRecording: Bool) -> [Output] {
        guard isTouching || awaitsLift else { return [] }
        let wasHeld = isHeldIntoVideo
        let endedFirst = awaitsLift
        isTouching = false
        isHeldIntoVideo = false
        awaitsLift = false
        if wasHeld && endedFirst {
            return []
        }
        if isRecording {
            return [.videoStopped]
        }
        return wasHeld ? [] : [.photo]
    }

    /// The touch ended without a lift told first, as when the system takes it for an alert, a call or Control Centre:
    /// a recording this touch held stops, so nothing records without a finger; a tap takes no photo unless its lift is
    /// told next.
    func touchEnded(isRecording: Bool) -> [Output] {
        guard isTouching else { return [] }
        isTouching = false
        awaitsLift = true
        return isHeldIntoVideo && isRecording ? [.videoStopped] : []
    }

    /// What activating the button does, as VoiceOver's double tap, Voice Control or a keyboard does: a photo, or, while
    /// a video records, stop it.
    nonisolated static func activation(isRecording: Bool) -> [Output] {
        isRecording ? [.videoStopped] : [.photo]
    }

    /// What the named action "Record video" does: start a video, which records until the button is activated again;
    /// nothing while one already records.
    nonisolated static func recordAction(isRecording: Bool) -> [Output] {
        isRecording ? [] : [.videoStarted]
    }
}
