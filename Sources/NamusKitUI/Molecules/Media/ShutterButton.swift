import NamusKitCore
import SwiftUI

/// A camera's shutter: tap for a photo, press and hold for a video, which records until the finger lifts, with a ring
/// while it records; in video mode, a tap starts a video and the next tap stops it.
///
/// ```swift
/// @State private var isRecording = false
///
/// ShutterButton(isRecording: $isRecording, recordingProgress: camera.recordedShare) {
///     camera.takePhoto()
/// } onVideoStart: {
///     camera.startRecording()
/// } onVideoStop: {
///     camera.stopRecording()
/// }
/// ```
///
/// A press held for the tokens' hold time, the kit's long press unless they say, starts a video, and lifting the finger
/// stops it; a tap while a video records stops it too. In video mode, as ``CaptureControls``' choice of photo or video
/// sets it, a tap starts a video and the next tap stops it, a press held counting as a tap. The app keeps whether it
/// records in `isRecording`, so it can stop a recording itself, such as at its longest, by setting it to false. The
/// button is a disc on the theme's surface over media, as wide as a ring of the tokens' control size, and dims while a
/// finger is on it; while it records, its mark turns from a disc into a square in the recording tone and a ring as wide
/// as the button counts round it, filling with `recordingProgress` or turning while that's nil, so recording never
/// shows by colour alone. Each photo plays the theme's impact haptic. Disabled, as `.disabled(true)` makes it, it
/// fades, takes no photo, starts no video and offers no action; a video it records still stops as the finger lifts, so
/// nothing records without a finger.
///
/// - States: idle; pressed; recording, with or without its progress; disabled; in photo mode or video mode.
/// - Interactions: tap; press and hold, then lift.
///
/// VoiceOver reads it as a button, "Take photo", whose double tap takes one, with "Record video" among its actions
/// while it's enabled, which starts a video that records until the button, then "Stop recording", is activated again;
/// in video mode, as "Record video", whose double tap starts one, with no action beside it. Voice Control answers to
/// the same words, and VoiceOver announces "Recording video" as a video starts and "Video recording stopped" as it
/// stops, whoever stopped it. It shows the theme's focus ring and takes taps over at least ``HitArea/minimumSize``. It
/// writes to the log under "ui.shutter-button", at info, each photo, each video started, with whether a touch or an
/// activation, the named action or in video mode the button's own, started it, and each video stopped, by the button
/// or, as it sets `isRecording` to false, by the app.
///
/// Don't use it for anything but a camera's shutter: a button that starts a recording of sound is a send button's
/// microphone. The kit draws no camera: the app's preview sits behind it.
///
/// - Made of: a circle on the theme's surface over media, its mark in the surface's colour or the recording tone, and
///   a progress view in ``RingProgressViewStyle``, from ``ShutterButtonTokens``. Its touch has rules of its own rather
///   than `holdAction(duration:progress:label:perform:)`'s, which acts once and takes no tap: a tap here takes a photo,
///   and lifting the finger stops the video. Its hold time is the kit's long press, as ``SendButton``'s is.
/// - Used by: ``CaptureControls``, and an app's camera screens.
public struct ShutterButton: View {
    private let isRecording: Binding<Bool>
    private let mode: CaptureMode
    private let recordingProgress: Double?
    private let onPhoto: () -> Void
    private let onVideoStart: () -> Void
    private let onVideoStop: () -> Void

    /// Creates a shutter button.
    ///
    /// - Parameters:
    ///   - isRecording: Whether a video records: the button sets it as a hold starts one and as it stops, and the app
    ///     may set it to false to stop one itself.
    ///   - mode: What a tap takes: a photo, the default, with a hold for a video; or a video, which the next tap stops.
    ///   - recordingProgress: How much of the longest video has been recorded, from 0 to 1, for the ring; nil, the
    ///     default, turns the ring instead.
    ///   - onPhoto: What a tap does in photo mode: take a photo.
    ///   - onVideoStart: What a hold, the named action, or in video mode a tap, does: start a video.
    ///   - onVideoStop: What lifting the finger, or activating the button while it records, does: stop the video.
    public init(
        isRecording: Binding<Bool>,
        mode: CaptureMode = .photo,
        recordingProgress: Double? = nil,
        onPhoto: @escaping () -> Void,
        onVideoStart: @escaping () -> Void,
        onVideoStop: @escaping () -> Void
    ) {
        self.isRecording = isRecording
        self.mode = mode
        self.recordingProgress = recordingProgress
        self.onPhoto = onPhoto
        self.onVideoStart = onVideoStart
        self.onVideoStop = onVideoStop
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.viewClock) private var clock
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @GestureState private var touchIsDown = false
    @State private var gesture = ShutterButtonGesture()
    @State private var photos = 0
    /// What the button last set `isRecording` to, until the change reaches it: so a change it didn't make is the app's.
    @State private var recordingSetByButton: Bool?

    /// The button.
    public var body: some View {
        let tokens = theme.components.shutterButton
        let recording = isRecording.wrappedValue
        Button {
            run(
                ShutterButtonGesture.activation(isRecording: isRecording.wrappedValue, mode: mode),
                source: .accessibilityAction
            )
        } label: {
            ShutterFace(isRecording: recording, recordingProgress: recordingProgress, tokens: tokens)
        }
        .buttonStyle(MarkButtonStyle(focusShape: .circle))
        // The touch below takes the press from the button, so the button can't show it: the face dims here instead.
        .pressResponse(isPressed: gesture.isTouching, settles: false)
        .highPriorityGesture(touches)
        .viewAccessibility(
            ShutterButtonLook.accessibility(isRecording: recording, isEnabled: isEnabled, mode: mode)
        ) { output in
            run([output], source: .accessibilityAction)
        }
        .haptic(.impact, trigger: photos)
        .task(id: gesture.pressCount) {
            let outputs = await gesture.waitForHold(
                tokens.resolvedHoldDuration,
                stopwatch: clock.stopwatch(),
                mode: mode
            ) {
                isRecording.wrappedValue
            }
            run(outputs, source: .gesture)
        }
        .onChange(of: touchIsDown) { _, isDown in
            // A touch the system took ends without `onEnded`: it ends here, so nothing records without a finger.
            guard !isDown else { return }
            run(gesture.touchEnded(isRecording: isRecording.wrappedValue), source: .gesture)
        }
        .onChange(of: recording) { _, recording in
            ShutterButtonLook.recordingChanged(
                to: recording,
                setByButton: recordingSetByButton,
                events: ShutterButtonEvents(log: log)
            )
            recordingSetByButton = nil
            ShutterButtonLook.announce(isRecording: recording, locale: locale, announcer: announcer)
        }
    }

    /// The touch: a finger going down starts the wait for the hold, and lifting it takes a photo or stops a video.
    private var touches: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touchIsDown) { _, isDown, _ in isDown = true }
            .onChanged { _ in
                run(gesture.pressed(), source: .gesture)
            }
            .onEnded { _ in
                run(gesture.released(isRecording: isRecording.wrappedValue, mode: mode), source: .gesture)
            }
    }

    /// Does what `outputs` ask, in order, those the button's state allows: each written, the recording set, and the
    /// app's closure run.
    private func run(_ outputs: [ShutterButtonGesture.Output], source: ActionSource) {
        for output in ShutterButtonLook.allowed(outputs, isEnabled: isEnabled) {
            ShutterButtonLook.perform(
                output,
                source: source,
                isRecording: isRecording,
                events: ShutterButtonEvents(log: log)
            ) { output in
                switch output {
                case .photo:
                    photos += 1
                    onPhoto()
                case .videoStarted:
                    recordingSetByButton = true
                    onVideoStart()
                case .videoStopped:
                    recordingSetByButton = false
                    onVideoStop()
                }
            }
        }
    }
}

/// The shutter's disc, its mark, and the ring while it records, exactly as wide as the disc.
private struct ShutterFace: View {
    let isRecording: Bool
    let recordingProgress: Double?
    let tokens: ShutterButtonTokens

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let side = ShutterButtonLook.diameter(tokens, in: theme, textScale: textScale)
        let tone = tokens.resolvedRecordingTone
        let mark = ShutterButtonLook.markSide(diameter: side, isRecording: isRecording)
        SurfaceShape.roundedRectangle(radius: isRecording ? theme.corners.small : mark / 2)
            .fill(isRecording ? AnyShapeStyle(theme.palette[tone].fill) : AnyShapeStyle(.foreground))
            .frame(width: mark, height: mark)
            .frame(width: side, height: side)
            .surface(.overlayOnMedia, in: Circle())
            .overlay {
                if isRecording {
                    ShutterButtonLook.ring(progress: recordingProgress)
                        .progressViewStyle(ShutterButtonLook.ringStyle(tone: tone, diameter: side))
                        .viewAccessibility(.hidden)
                }
            }
            .opacity(isEnabled ? 1 : theme.opacities.disabled)
            .motion(.quick, value: isRecording)
    }
}

#Preview("Shutter button") {
    @Previewable @State var isRecording = false
    ThemesPreview {
        MediaBackdrop {
            HStack {
                ShutterButton(isRecording: $isRecording) {} onVideoStart: {} onVideoStop: {}
                ShutterButton(isRecording: .constant(true), recordingProgress: 0.4) {} onVideoStart: {} onVideoStop: {}
                ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
                    .disabled(true)
            }
        }
    }
}
