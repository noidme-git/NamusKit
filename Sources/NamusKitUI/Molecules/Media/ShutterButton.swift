import NamusKitCore
import SwiftUI

/// A camera's shutter: tap for a photo, press and hold for a video, which records until the finger lifts, with a ring
/// while it records.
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
/// stops it; a tap while a video records stops it too. The app keeps whether it records in `isRecording`, so it can
/// stop a recording itself, such as at its longest, by setting it to false. The button is a disc on the theme's surface
/// over media, as wide as a ring of the tokens' control size, and dims while a finger is on it; while it records, its
/// mark turns from a disc into a square in the recording tone and a ring as wide as the button counts round it,
/// filling with `recordingProgress` or turning while that's nil, so recording never shows by colour alone. Each photo
/// plays the theme's impact haptic. Disabled, as `.disabled(true)` makes it, it fades, takes no photo, starts no video
/// and offers no action; a video it records still stops as the finger lifts, so nothing records without a finger.
///
/// - States: idle; pressed; recording, with or without its progress; disabled.
/// - Interactions: tap; press and hold, then lift.
///
/// VoiceOver reads it as a button, "Take photo", whose double tap takes one, with "Record video" among its actions
/// while it's enabled, which starts a video that records until the button, then "Stop recording", is activated again.
/// Voice Control answers to the same words, and VoiceOver announces "Recording video" as a video starts and "Video
/// recording stopped" as it stops, whoever stopped it. It shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``. It writes to the log under "ui.shutter-button", at info, each photo, each video started,
/// with whether a hold or the named action started it, and each video stopped, by the button or, as it sets
/// `isRecording` to false, by the app.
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
    private let recordingProgress: Double?
    private let onPhoto: () -> Void
    private let onVideoStart: () -> Void
    private let onVideoStop: () -> Void

    /// Creates a shutter button.
    ///
    /// - Parameters:
    ///   - isRecording: Whether a video records: the button sets it as a hold starts one and as it stops, and the app
    ///     may set it to false to stop one itself.
    ///   - recordingProgress: How much of the longest video has been recorded, from 0 to 1, for the ring; nil, the
    ///     default, turns the ring instead.
    ///   - onPhoto: What a tap does: take a photo.
    ///   - onVideoStart: What a hold, or the named action, does: start a video.
    ///   - onVideoStop: What lifting the finger, or activating the button while it records, does: stop the video.
    public init(
        isRecording: Binding<Bool>,
        recordingProgress: Double? = nil,
        onPhoto: @escaping () -> Void,
        onVideoStart: @escaping () -> Void,
        onVideoStop: @escaping () -> Void
    ) {
        self.isRecording = isRecording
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
            run(ShutterButtonGesture.activation(isRecording: isRecording.wrappedValue), source: .accessibilityAction)
        } label: {
            ShutterFace(isRecording: recording, recordingProgress: recordingProgress, tokens: tokens)
        }
        .buttonStyle(MarkButtonStyle(focusShape: .circle))
        // The touch below takes the press from the button, so the button can't show it: the face dims here instead.
        .pressResponse(isPressed: gesture.isTouching, settles: false)
        .highPriorityGesture(touches)
        .viewAccessibility(ShutterButtonLook.accessibility(isRecording: recording, isEnabled: isEnabled)) { output in
            run([output], source: .accessibilityAction)
        }
        .haptic(.impact, trigger: photos)
        .task(id: gesture.pressCount) {
            let outputs = await gesture.waitForHold(tokens.resolvedHoldDuration, stopwatch: clock.stopwatch()) {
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
                run(gesture.released(isRecording: isRecording.wrappedValue), source: .gesture)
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

/// What a shutter button shows, what VoiceOver hears of it, and what each of its outputs does: pure value code, which
/// writes only what its caller passes it.
enum ShutterButtonLook {
    /// The mark's width as a share of the button's: a disc with a rim of the surface round it while idle.
    static let idleMarkShare: CGFloat = 0.78
    /// The mark's width as a share of the button's while it records: a square well inside the ring.
    static let recordingMarkShare: CGFloat = 0.4

    /// The button's width with `tokens` in `theme`, while text is drawn at `textScale` times its default size: a
    /// ring's of the tokens' control size, never under the smallest side a control takes taps over.
    static func diameter(_ tokens: ShutterButtonTokens, in theme: ResolvedTheme, textScale: CGFloat) -> CGFloat {
        max(RingMetrics.side(tokens.resolvedControlSize, sizes: theme.sizes, textScale: textScale), HitArea.minimumSize)
    }

    /// The mark's width on a button `diameter` wide.
    static func markSide(diameter: CGFloat, isRecording: Bool) -> CGFloat {
        diameter * (isRecording ? recordingMarkShare : idleMarkShare)
    }

    /// The ring's style while a video records: in `tone`, exactly as wide as the button, `diameter`, which it rings.
    @MainActor
    static func ringStyle(tone: Tone, diameter: CGFloat) -> RingProgressViewStyle {
        RingProgressViewStyle(tone: tone, side: diameter)
    }

    /// The outputs the button does in its state: all while it's enabled; disabled, only a video stopping, so a video
    /// it records still stops as the finger lifts, and nothing starts.
    static func allowed(_ outputs: [ShutterButtonGesture.Output], isEnabled: Bool) -> [ShutterButtonGesture.Output] {
        isEnabled ? outputs : outputs.filter { $0 == .videoStopped }
    }

    /// The ring while a video records: filling with `progress`, kept between 0 and 1, or turning while it's nil.
    @ViewBuilder
    static func ring(progress: Double?) -> some View {
        if let progress {
            ProgressView(value: TrackLook.share(progress))
        } else {
            ProgressView()
        }
    }

    /// What VoiceOver hears of the button: "Take photo", with "Record video" among its actions while it's enabled, or
    /// "Stop recording" while a video records; Voice Control answers to the same words. Disabled, it offers no action.
    static func accessibility(isRecording: Bool, isEnabled: Bool) -> ViewAccessibility {
        let name = isRecording ? stopRecording : takePhoto
        let outputs = isEnabled ? ShutterButtonGesture.recordAction(isRecording: isRecording) : []
        let actions = outputs.map { output in
            ViewAccessibility.NamedAction(.kit(recordVideo), runs: output)
        }
        return ViewAccessibility(
            label: .words(.kit(name)),
            actions: actions,
            inputLabels: [.kit(name)]
        )
    }

    /// What `output` does: writes it to `events`, from `source` for a video started, sets `isRecording` for a video
    /// started or stopped, then hands it to `run`, which runs the app's closure for it.
    @MainActor
    static func perform(
        _ output: ShutterButtonGesture.Output,
        source: ActionSource,
        isRecording: Binding<Bool>,
        events: ShutterButtonEvents,
        run: (ShutterButtonGesture.Output) -> Void
    ) {
        switch output {
        case .photo:
            events.photoTapped()
        case .videoStarted:
            events.videoStarted(source: source)
            isRecording.wrappedValue = true
        case .videoStopped:
            events.videoStopped()
            isRecording.wrappedValue = false
        }
        run(output)
    }

    /// What the button writes as `isRecording` changes to `recording`, where the button last set it to `setByButton`,
    /// or nil where it hasn't since the last change: a video the app stopped, as it set `isRecording` to false. A
    /// change the button made itself was written as it made it.
    static func recordingChanged(to recording: Bool, setByButton: Bool?, events: ShutterButtonEvents) {
        if !recording, setByButton != false {
            events.videoStoppedByApp()
        }
    }

    /// Announces a video starting or stopping, in `locale`, through `announcer`.
    @MainActor
    static func announce(isRecording: Bool, locale: Locale, announcer: Announcer) {
        var words = isRecording ? recordingVideo : recordingStopped
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// "Take photo": the button's name while it's idle.
    static var takePhoto: LocalizedStringResource {
        LocalizedStringResource(
            "Take photo",
            bundle: #bundle,
            comment: "The name of a camera's shutter button: activating it takes a photo."
        )
    }

    /// "Record video": the action that starts a video in place of holding the button.
    static var recordVideo: LocalizedStringResource {
        LocalizedStringResource(
            "Record video",
            bundle: #bundle,
            comment: """
                An action on a camera's shutter button, offered by VoiceOver and Voice Control in place of holding \
                the button: it starts recording a video, which goes on until the button is activated again.
                """
        )
    }

    /// "Stop recording": the button's name while a video records.
    static var stopRecording: LocalizedStringResource {
        LocalizedStringResource(
            "Stop recording",
            bundle: #bundle,
            comment: "The name of a camera's shutter button while it records a video: activating it stops the video."
        )
    }

    /// "Recording video": what VoiceOver announces as a video starts.
    static var recordingVideo: LocalizedStringResource {
        LocalizedStringResource(
            "Recording video",
            bundle: #bundle,
            comment: "What VoiceOver announces as a camera starts recording a video."
        )
    }

    /// "Video recording stopped": what VoiceOver announces as a video stops.
    static var recordingStopped: LocalizedStringResource {
        LocalizedStringResource(
            "Video recording stopped",
            bundle: #bundle,
            comment: "What VoiceOver announces as a camera stops recording a video, whoever stopped it."
        )
    }
}

/// What a shutter button writes to the log, under "ui.shutter-button": each photo, each video started, with whether a
/// hold or the named action started it, and each video stopped, by the button or by the app.
struct ShutterButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.shutter-button"

    /// Events written to `log`, under the shutter button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person took a photo.
    func photoTapped() {
        log.info("photoTapped")
    }

    /// A video started, from a hold or the named action.
    func videoStarted(source: ActionSource) {
        log.info("videoStarted source=\(name: source)")
    }

    /// The video stopped, as the finger lifted or the button was activated again.
    func videoStopped() {
        log.info("videoStopped")
    }

    /// The app stopped the video, as it set `isRecording` to false.
    func videoStoppedByApp() {
        log.info("videoStopped source=app")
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
