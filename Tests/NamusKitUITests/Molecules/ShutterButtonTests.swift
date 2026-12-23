import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The camera's shutter as drawn: its words, its announcements, its log, its tokens and its ring; its touch has
/// ``ShutterButtonGestureTests``.
@MainActor
struct ShutterButtonTests {
    static let english = Locale(identifier: "en_IN")

    // MARK: - Words, actions and announcements

    @Test("It reads Take photo, with Record video among its actions; Stop recording while it records, with none")
    func words() {
        let idle = AccessibilityWords(ShutterButtonLook.accessibility(isRecording: false, isEnabled: true))
        #expect(idle.label == "Take photo")
        #expect(idle.actionNames == ["Record video"])
        #expect(idle.inputLabels == ["Take photo"], "Voice Control answers to the same words")
        let recording = AccessibilityWords(ShutterButtonLook.accessibility(isRecording: true, isEnabled: true))
        #expect(recording.label == "Stop recording")
        #expect(recording.actionNames.isEmpty)
        #expect(recording.inputLabels == ["Stop recording"])
    }

    @Test("In video mode it reads Record video, which its double tap does, with no action beside; Stop recording after")
    func videoModeWords() {
        let idle = AccessibilityWords(
            ShutterButtonLook.accessibility(isRecording: false, isEnabled: true, mode: .video)
        )
        #expect(idle.label == "Record video")
        #expect(idle.actionNames.isEmpty)
        #expect(idle.inputLabels == ["Record video"], "Voice Control answers to the same words")
        let recording = ShutterButtonLook.accessibility(isRecording: true, isEnabled: true, mode: .video)
        #expect(recording == ShutterButtonLook.accessibility(isRecording: true, isEnabled: true))
    }

    @Test("Given video mode, the drawn button applies video mode's words, whose double tap starts a video")
    func videoModeDrawn() {
        let button = ShutterButton(isRecording: .constant(false), mode: .video) {} onVideoStart: {} onVideoStop: {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(ShutterButtonLook.accessibility(isRecording: false, isEnabled: true, mode: .video)))
        #expect(!applied.contains(ShutterButtonLook.accessibility(isRecording: false, isEnabled: true)))
    }

    @Test("Drawn, it applies its words and the chrome that draws the focus ring and takes taps over the minimum")
    func drawn() {
        let button = ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(ShutterButtonLook.accessibility(isRecording: false, isEnabled: true)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("Disabled, it offers no Record video, so VoiceOver and Voice Control can't start a video either")
    func disabledOffersNothing() throws {
        let isRecording = HeldValue(false)
        var started = 0
        let drawn = DrawnAccessibility(
            ShutterButton(isRecording: isRecording.binding) {} onVideoStart: { started += 1 } onVideoStop: {}
                .environment(\.announcer, Announcer { _ in })
                .disabled(true)
        )
        #expect(drawn.applied.contains(ShutterButtonLook.accessibility(isRecording: false, isEnabled: false)))
        #expect(ShutterButtonLook.accessibility(isRecording: false, isEnabled: false).actions.isEmpty)
        #expect(AccessibilityWords(ShutterButtonLook.accessibility(isRecording: false, isEnabled: false)).label
            == "Take photo")
        #expect(throws: DrawnAccessibility.Missing.self) { try drawn.performAction(named: "Record video") }
        #expect(started == 0)
        #expect(isRecording.value == false)
    }

    @Test("Disabled, it takes no photo and starts no video, but a video it records still stops")
    func disabledStartsNothing() {
        let all: [ShutterButtonGesture.Output] = [.photo, .videoStarted, .videoStopped]
        #expect(ShutterButtonLook.allowed(all, isEnabled: true) == all)
        #expect(ShutterButtonLook.allowed(all, isEnabled: false) == [.videoStopped])
    }

    @Test("VoiceOver's Record video starts a video: the app's closure, the recording set, written as from the action")
    func namedActionRecords() throws {
        let log = ComponentLog()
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

    @Test("A video the app stops, by setting isRecording to false, is written once, as stopped by the app")
    func appStops() {
        let log = ComponentLog()
        func button(isRecording: Bool) -> some View {
            ShutterButton(isRecording: .constant(isRecording)) {} onVideoStart: {} onVideoStop: {}
                .environment(\.announcer, Announcer { _ in })
                .log(log.log)
        }
        let stage = Stage(button(isRecording: true))
        stage.show(button(isRecording: false))
        #expect(log.written == [LogCoverageTests.Written(.info, "videoStopped source=app")])
    }

    @Test("A change to isRecording the button made itself was written as it made it, so it isn't written again")
    func recordingChanged() {
        let log = ComponentLog()
        let events = ShutterButtonEvents(log: log.log)
        ShutterButtonLook.recordingChanged(to: false, setByButton: false, events: events)
        ShutterButtonLook.recordingChanged(to: true, setByButton: true, events: events)
        ShutterButtonLook.recordingChanged(to: true, setByButton: nil, events: events)
        #expect(log.written.isEmpty, "the button's own stop and start, and a start the app made")
        ShutterButtonLook.recordingChanged(to: false, setByButton: nil, events: events)
        ShutterButtonLook.recordingChanged(to: false, setByButton: true, events: events)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "videoStopped source=app"),
            LogCoverageTests.Written(.info, "videoStopped source=app")
        ])
    }

    @Test("Each output is written at info, a video started with how, then sets the recording and runs the app's")
    func performs() {
        let log = ComponentLog()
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
        #expect(isRecording.value == false)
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
        #expect(standard.resolvedHoldDuration == TokenSafety.seconds(LongPress.duration), "the kit's long press")
        #expect(standard.resolvedHoldDuration == SendButtonTokens().resolvedScheduleHold, "held as Send is")
        #expect(standard.resolvedRecordingTone == .danger)
        let side = RingMetrics.side(.extraLarge, sizes: theme.sizes, textScale: 1)
        #expect(ShutterButtonLook.diameter(standard, in: theme, textScale: 1) == max(side, HitArea.minimumSize))
        let small = ShutterButtonTokens(controlSize: .mini)
        #expect(ShutterButtonLook.diameter(small, in: theme, textScale: 1) >= HitArea.minimumSize)
        #expect(ShutterButtonTokens(holdDuration: .zero).resolvedHoldDuration == ShutterButtonTokens.shortestHold)
        #expect(ShutterButtonTokens(holdDuration: .seconds(-2)).resolvedHoldDuration == 0.1)
        let custom = standard.overridden(
            by: ShutterButtonTokens(holdDuration: .milliseconds(300), recordingTone: .accent)
        )
        #expect(custom.resolvedHoldDuration == 0.3)
        #expect(custom.resolvedRecordingTone == .accent)
        #expect(Theme.Components().names(differingFrom: Theme.Components(shutterButton: custom)) == ["shutterButton"])
    }

    /// The disc grew with the body's text scale and the ring with the caption's, so at xxxLarge the ring was about 8
    /// points smaller than the disc, and at the mini size 32 points inside a 44-point button.
    @Test(
        "Its recording ring is exactly as wide as the button, at every text size and control size",
        arguments: [ControlSize.mini, .small, .regular, .large, .extraLarge], [1, 1.25, 1.35, 1.5, 2] as [CGFloat]
    )
    func ringFitsButton(size: ControlSize, textScale: CGFloat) {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let tokens = ShutterButtonTokens(controlSize: size)
        let diameter = ShutterButtonLook.diameter(tokens, in: theme, textScale: textScale)
        let style = ShutterButtonLook.ringStyle(tone: .danger, diameter: diameter)
        let side = RingProgressLook.side(style.side, controlSize: size, sizes: theme.sizes, textScale: 1)
        #expect(side == diameter)
    }

    /// The frame leaves room round the button for the shadow of its surface over media, which the elevated family
    /// raises to its third level, so its shadow reaches further than a 120-point frame round an 80-point button.
    /// Idle and recording, each in both directions.
    nonisolated static let statesAndDirections: [(isRecording: Bool, direction: LayoutDirection)] = [false, true]
        .flatMap { isRecording in ComponentDirection.directions.map { (isRecording, $0) } }

    @Test(
        "It draws inside its frame, idle and recording, in both directions, in every theme",
        arguments: Theme.Family.allCases, statesAndDirections
    )
    func draws(family: Theme.Family, state: (isRecording: Bool, direction: LayoutDirection)) throws {
        let button = ShutterButton(isRecording: .constant(state.isRecording), recordingProgress: 0.3) {
        } onVideoStart: {
        } onVideoStop: {
        }
        try ComponentDirection.expectDraws(button, width: 160, height: 160, family: family, direction: state.direction)
    }

    @Test("It keeps its size, inside its frame, at the largest text size", arguments: ScriptRenderingTests.textSizes)
    func largestText(textSize: DynamicTypeSize) throws {
        let button = ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        try ComponentScripts.expectInside(button, textSize: textSize)
    }
}
