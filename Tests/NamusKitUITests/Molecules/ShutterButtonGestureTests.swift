import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitUI

/// The camera shutter's touch: the rules that tell a tap from a hold, and the wait for the hold on a test clock.
@MainActor
struct ShutterButtonGestureTests {
    // MARK: - The touch's rules

    @Test("A tap, the finger lifting before the hold time, takes a photo")
    func tapTakesPhoto() {
        let gesture = ShutterButtonGesture()
        #expect(gesture.pressed().isEmpty)
        #expect(gesture.isTouching, "the button shows itself pressed")
        #expect(gesture.released(isRecording: false) == [.photo])
        #expect(gesture.isTouching == false)
    }

    @Test("A press held for the hold time starts a video; lifting the finger stops it, with no photo")
    func holdRecords() {
        let gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        #expect(gesture.holdReached(isRecording: false) == [.videoStarted])
        #expect(gesture.holdReached(isRecording: true).isEmpty, "a hold starts one video")
        #expect(gesture.released(isRecording: true) == [.videoStopped])
    }

    @Test("A hold whose video the app already stopped, at its longest, does nothing more as the finger lifts")
    func appStoppedFirst() {
        let gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        _ = gesture.holdReached(isRecording: false)
        #expect(gesture.released(isRecording: false).isEmpty, "no photo after a video")
    }

    @Test("In video mode a tap starts a video and the next stops it; a hold records only as the finger lifts")
    func videoModeTaps() {
        let gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        #expect(gesture.holdReached(isRecording: false, mode: .video).isEmpty, "a hold is a slow tap")
        #expect(gesture.released(isRecording: false, mode: .video) == [.videoStarted])
        _ = gesture.pressed()
        #expect(gesture.released(isRecording: true, mode: .video) == [.videoStopped])
        #expect(gesture.touchEnded(isRecording: true).isEmpty, "no finger holds a video a tap started")
    }

    @Test("In video mode activating it starts a video and stops it, and Record Video isn't offered beside it")
    func videoModeActivation() {
        #expect(ShutterButtonGesture.activation(isRecording: false, mode: .video) == [.videoStarted])
        #expect(ShutterButtonGesture.activation(isRecording: true, mode: .video) == [.videoStopped])
        #expect(ShutterButtonGesture.recordAction(isRecording: false, mode: .video).isEmpty)
        #expect(ShutterButtonGesture.activation(isRecording: false, mode: .photo) == [.photo])
        #expect(ShutterButtonGesture.recordAction(isRecording: false, mode: .photo) == [.videoStarted])
    }

    @Test("A tap while a video records stops it; a hold while one records starts none")
    func tapStops() {
        let gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        #expect(gesture.holdReached(isRecording: true).isEmpty)
        #expect(gesture.released(isRecording: true) == [.videoStopped])
    }

    @Test("A touch the system takes stops the video it held, and a tap it takes, which no lift follows, takes no photo")
    func systemTakesTouch() {
        let held = ShutterButtonGesture()
        _ = held.pressed()
        _ = held.holdReached(isRecording: false)
        #expect(held.touchEnded(isRecording: true) == [.videoStopped])
        #expect(held.released(isRecording: false).isEmpty, "its end already stopped the video")
        let tapped = ShutterButtonGesture()
        _ = tapped.pressed()
        #expect(tapped.touchEnded(isRecording: false).isEmpty)
        #expect(tapped.holdReached(isRecording: false).isEmpty, "the wait ended with the touch")
        #expect(tapped.pressed().isEmpty, "the next touch starts afresh")
        #expect(tapped.released(isRecording: false) == [.photo])
    }

    /// SwiftUI tells of a lift in `onEnded` and of the touch's end through its gesture state: if the end came first, a
    /// tap was taken for one the system took, and took no photo.
    @Test("A lift told after the touch's end is still its own: a tap takes its photo, a tap while one records stops")
    func liftAfterEnd() {
        let tap = ShutterButtonGesture()
        _ = tap.pressed()
        #expect(tap.touchEnded(isRecording: false).isEmpty)
        #expect(tap.released(isRecording: false) == [.photo])
        #expect(tap.released(isRecording: false).isEmpty, "one lift, one photo")
        let stop = ShutterButtonGesture()
        _ = stop.pressed()
        #expect(stop.touchEnded(isRecording: true).isEmpty, "the touch held no video of its own")
        #expect(stop.released(isRecording: true) == [.videoStopped])
        let lifted = ShutterButtonGesture()
        _ = lifted.pressed()
        #expect(lifted.released(isRecording: false) == [.photo])
        #expect(lifted.touchEnded(isRecording: false).isEmpty, "the end told after a lift does nothing more")
    }

    @Test("Each new touch, and only a new one, restarts the wait for the hold")
    func pressCount() {
        let gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        _ = gesture.pressed()
        #expect(gesture.pressCount == 1, "a finger moving is the same touch")
        _ = gesture.released(isRecording: false)
        _ = gesture.pressed()
        #expect(gesture.pressCount == 2)
    }

    @Test("Activating the button takes a photo, or stops the video; the named action starts one, unless one records")
    func activations() {
        #expect(ShutterButtonGesture.activation(isRecording: false) == [.photo])
        #expect(ShutterButtonGesture.activation(isRecording: true) == [.videoStopped])
        #expect(ShutterButtonGesture.recordAction(isRecording: false) == [.videoStarted])
        #expect(ShutterButtonGesture.recordAction(isRecording: true).isEmpty)
    }

    // MARK: - The hold, on the view's clock

    @Test("A press held for the hold time on the clock starts a video, after waiting exactly that long")
    func holdOnTheClock() async {
        let gesture = ShutterButtonGesture()
        let clock = ManualClock()
        _ = gesture.pressed()
        let hold = Task { await gesture.waitForHold(0.5, stopwatch: Stopwatch(clock)) { false } }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == TestInstant(offset: .milliseconds(500)))
        clock.advance(by: .milliseconds(500))
        #expect(await hold.value == [.videoStarted])
        #expect(gesture.released(isRecording: true) == [.videoStopped])
    }

    @Test("A finger lifted before the hold time takes a photo, and the wait that then runs out starts nothing")
    func liftBeforeTheHold() async {
        let gesture = ShutterButtonGesture()
        let clock = ManualClock()
        _ = gesture.pressed()
        let hold = Task { await gesture.waitForHold(0.5, stopwatch: Stopwatch(clock)) { false } }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .milliseconds(300))
        #expect(gesture.released(isRecording: false) == [.photo])
        clock.advance(by: .milliseconds(200))
        #expect(await hold.value.isEmpty)
    }

    @Test("A wait from an earlier touch starts nothing for the next one; a cancelled wait, nothing at all")
    func staleAndCancelledWaits() async {
        let gesture = ShutterButtonGesture()
        let clock = ManualClock()
        _ = gesture.pressed()
        let stale = Task { await gesture.waitForHold(0.5, stopwatch: Stopwatch(clock)) { false } }
        await clock.waitForSleepers(count: 1)
        _ = gesture.released(isRecording: false)
        _ = gesture.pressed()
        clock.advance(by: .milliseconds(500))
        #expect(await stale.value.isEmpty, "the new touch waits on its own")
        let cancelled = Task { await gesture.waitForHold(0.5, stopwatch: Stopwatch(clock)) { false } }
        await clock.waitForSleepers(count: 1)
        cancelled.cancel()
        #expect(await cancelled.value.isEmpty)
        let untouched = ShutterButtonGesture()
        #expect(await untouched.waitForHold(0.5, stopwatch: Stopwatch(clock)) { false }.isEmpty)
    }
}
