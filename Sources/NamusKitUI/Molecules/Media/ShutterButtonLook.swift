import NamusKitCore
import SwiftUI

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

    /// What VoiceOver hears of the button in `mode`: "Take photo", with "Record video" among its actions while it's
    /// enabled, or in video mode "Record video" alone, which its double tap does; "Stop recording" while a video
    /// records. Voice Control answers to the same words. Disabled, it offers no action.
    static func accessibility(isRecording: Bool, isEnabled: Bool, mode: CaptureMode = .photo) -> ViewAccessibility {
        let name = if isRecording { stopRecording } else if mode == .video { recordVideo } else { takePhoto }
        let outputs = isEnabled ? ShutterButtonGesture.recordAction(isRecording: isRecording, mode: mode) : []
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

    /// "Record video": the action that starts a video in place of holding the button, and the button's name in video
    /// mode, whose activation starts one.
    static var recordVideo: LocalizedStringResource {
        LocalizedStringResource(
            "Record video",
            bundle: #bundle,
            comment: """
                An action on a camera's shutter button, offered by VoiceOver and Voice Control in place of holding \
                the button, and the button's name when the camera is set to video: it starts recording a video, which \
                goes on until the button is activated again.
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
/// touch or an activation started it, and each video stopped, by the button or by the app.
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

    /// A video started, from a touch, a hold or in video mode a tap, or an activation, the named action or in video
    /// mode the button's own.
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
