import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The camera's shutter: its touch's rules, its words, its announcements, its log and its tokens.
@MainActor
struct ShutterButtonTests {
    static let english = Locale(identifier: "en_IN")

    // MARK: - The touch's rules

    @Test("A tap, the finger lifting before the hold time, takes a photo")
    func tapTakesPhoto() {
        var gesture = ShutterButtonGesture()
        #expect(gesture.pressed().isEmpty)
        #expect(gesture.isTouching)
        #expect(gesture.released(isRecording: false) == [.photo])
        #expect(!gesture.isTouching)
    }

    @Test("A press held for the hold time starts a video; lifting the finger stops it, with no photo")
    func holdRecords() {
        var gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        #expect(gesture.holdReached(isRecording: false) == [.videoStarted])
        #expect(gesture.holdReached(isRecording: true).isEmpty, "a hold starts one video")
        #expect(gesture.released(isRecording: true) == [.videoStopped])
    }

    @Test("A hold whose video the app already stopped, at its longest, does nothing more as the finger lifts")
    func appStoppedFirst() {
        var gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        _ = gesture.holdReached(isRecording: false)
        #expect(gesture.released(isRecording: false).isEmpty, "no photo after a video")
    }

    @Test("A tap while a video records stops it; a hold while one records starts none")
    func tapStops() {
        var gesture = ShutterButtonGesture()
        _ = gesture.pressed()
        #expect(gesture.holdReached(isRecording: true).isEmpty)
        #expect(gesture.released(isRecording: true) == [.videoStopped])
    }

    @Test("A touch the system takes stops the video it held, and a tap it takes takes no photo")
    func cancelled() {
        var held = ShutterButtonGesture()
        _ = held.pressed()
        _ = held.holdReached(isRecording: false)
        #expect(held.touchCancelled(isRecording: true) == [.videoStopped])
        #expect(held.released(isRecording: true).isEmpty, "the touch already ended")
        var tapped = ShutterButtonGesture()
        _ = tapped.pressed()
        #expect(tapped.touchCancelled(isRecording: false).isEmpty)
        #expect(tapped.holdReached(isRecording: false).isEmpty, "the wait ended with the touch")
    }

    @Test("Each new touch, and only a new one, restarts the wait for the hold")
    func pressCount() {
        var gesture = ShutterButtonGesture()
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

    // MARK: - Words, actions and announcements

    @Test("It reads Take photo, with Record video among its actions; Stop recording while it records, with none")
    func words() {
        let idle = AccessibilityWords(ShutterButtonLook.accessibility(isRecording: false))
        #expect(idle.label == "Take photo")
        #expect(idle.actionNames == ["Record video"])
        #expect(idle.inputLabels == ["Take photo"], "Voice Control answers to the same words")
        let recording = AccessibilityWords(ShutterButtonLook.accessibility(isRecording: true))
        #expect(recording.label == "Stop recording")
        #expect(recording.actionNames.isEmpty)
        #expect(recording.inputLabels == ["Stop recording"])
    }

    @Test("Drawn, it applies its words and the chrome that draws the focus ring and takes taps over the minimum")
    func drawn() {
        let button = ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(ShutterButtonLook.accessibility(isRecording: false)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("VoiceOver's Record video starts a video: the app's closure, the recording set, written as from the action")
    func namedActionRecords() throws {
        let log = MoleculeLog()
        let isRecording = HeldValue(false)
        var started = 0
        let drawn = DrawnAccessibility(
            ShutterButton(isRecording: isRecording.binding) {} onVideoStart: { started += 1 } onVideoStop: {}
                .environment(\.announcer, Announcer { _ in })
                .log(log.log)
        )
        try drawn.performAction(named: "Record video")
        #expect(started == 1)
        #expect(isRecording.value)
        #expect(log.written.contains(LogCoverageTests.Written(.info, "videoStarted source=accessibilityAction")))
    }

    @Test("A video starting and stopping is announced, whoever stopped it")
    func announces() {
        let heard = HeardAnnouncements()
        func button(isRecording: Bool) -> some View {
            ShutterButton(isRecording: .constant(isRecording)) {} onVideoStart: {} onVideoStop: {}
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
        }
        let stage = Stage(button(isRecording: false))
        stage.show(button(isRecording: true))
        stage.show(button(isRecording: false))
        #expect(heard.words == ["Recording video", "Video recording stopped"])
    }

    @Test("Each output is written at info, a video started with how, then sets the recording and runs the app's")
    func performs() {
        let log = MoleculeLog()
        let isRecording = HeldValue(false)
        let events = ShutterButtonEvents(log: log.log)
        var ran: [ShutterButtonGesture.Output] = []
        let steps: [(ShutterButtonGesture.Output, ActionSource)] = [
            (.photo, .gesture), (.videoStarted, .gesture), (.videoStopped, .gesture)
        ]
        for (output, source) in steps {
            ShutterButtonLook.perform(output, source: source, isRecording: isRecording.binding, events: events) {
                ran.append($0)
            }
            if output == .videoStarted {
                #expect(isRecording.value)
            }
        }
        #expect(!isRecording.value)
        #expect(ran == [.photo, .videoStarted, .videoStopped])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "photoTapped"),
            LogCoverageTests.Written(.info, "videoStarted source=gesture"),
            LogCoverageTests.Written(.info, "videoStopped")
        ])
    }

    // MARK: - Look and tokens

    @Test("The mark is a disc with a rim while idle and a smaller square while recording")
    func mark() {
        #expect(ShutterButtonLook.markSide(diameter: 100, isRecording: false) == 78)
        #expect(ShutterButtonLook.markSide(diameter: 100, isRecording: true) == 40)
    }

    @Test("As wide as a ring of its control size and never under the minimum tap side; its hold never under 0.1 s")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ShutterButtonTokens()
        #expect(standard.resolvedControlSize == .extraLarge)
        #expect(standard.resolvedHoldDuration == .milliseconds(500))
        #expect(standard.resolvedRecordingTone == .danger)
        let side = RingMetrics.side(.extraLarge, sizes: theme.sizes, textScale: 1)
        #expect(standard.diameter(in: theme, textScale: 1) == max(side, HitArea.minimumSize))
        let small = ShutterButtonTokens(controlSize: .mini)
        #expect(small.diameter(in: theme, textScale: 1) >= HitArea.minimumSize)
        #expect(ShutterButtonTokens(holdDuration: .zero).resolvedHoldDuration == .milliseconds(100))
        let custom = standard.overridden(
            by: ShutterButtonTokens(holdDuration: .milliseconds(300), recordingTone: .accent)
        )
        #expect(custom.resolvedHoldDuration == .milliseconds(300))
        #expect(custom.resolvedRecordingTone == .accent)
        #expect(Theme.Components().names(differingFrom: Theme.Components(shutterButton: custom)) == ["shutterButton"])
    }

    @Test(
        "It draws inside its frame, idle and recording, in both directions, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        for isRecording in [false, true] {
            let button = ShutterButton(isRecording: .constant(isRecording), recordingProgress: 0.3) {
            } onVideoStart: {
            } onVideoStop: {
            }
            try MoleculeDirection.expectDraws(button, width: 120, height: 120, family: family, direction: direction)
        }
    }

    @Test("It keeps its size, inside its frame, at the largest text size", arguments: ScriptRenderingTests.textSizes)
    func largestText(textSize: DynamicTypeSize) throws {
        let button = ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        try MoleculeScripts.expectInside(button, textSize: textSize)
    }
}
