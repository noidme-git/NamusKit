import NamusKitCore
import SwiftUI

/// The controls over the app's camera preview: close and the flash along the top, the time a video has recorded, the
/// last captures, the shutter with the button that flips between the cameras, and the choice of photo or video.
///
/// ```swift
/// @State private var isRecording = false
/// @State private var mode = CaptureMode.photo
/// @State private var flash = FlashMode.automatic
///
/// CaptureControls(
///     isRecording: $isRecording,
///     mode: $mode,
///     recordingStartedAt: camera.recordingStart,
///     flash: $flash,
///     recent: camera.recentCaptures,
///     onPhoto: { camera.takePhoto() },
///     onVideoStart: { camera.startRecording() },
///     onVideoStop: { camera.stopRecording() },
///     onFlip: { camera.flip() },
///     onOpenRecent: { id in open(camera.capture(id)) },
///     onClose: { dismiss() },
///     preview: { CameraPreview(session: camera.session) }
/// )
/// ```
///
/// The kit draws no camera: the app's preview fills the space, and the controls sit over it. The shutter is a
/// ``ShutterButton``: a tap takes a photo, and a press held starts a video that records until the finger lifts, with
/// its ring. Where the app gives a `mode`, Photo and Video sit under the shutter in the system's segmented picker, on
/// the theme's surface for controls over media: in video mode a tap starts a video and the next tap stops it. The
/// choice hides while a video records, keeping its place, so the shutter never moves under a finger that holds it.
/// Close sits at the top's leading edge and the flash at its trailing edge, each on the theme's surface for
/// controls over media; while a video records, the time since the app's `recordingStartedAt` shows between them. The
/// flash shows its mode by its symbol, and a tap moves it on: off, on, automatic, off again. Over the shutter, the
/// last captures scroll sideways, each opening through `onOpenRecent` with its identifier, so a capture that lands or
/// goes between the drawing and the tap never opens another; flip sits at the shutter's trailing side, and
/// the shutter stays in the middle. A part the app doesn't give, its flash, flip, close or captures, isn't drawn.
/// Every part starts from the edge it belongs to, so the controls mirror in right-to-left languages.
///
/// - States: idle; recording, with the time and the ring; the flash off, on or automatic; with or without captures;
///   in photo mode or video mode, with or without the choice.
/// - Interactions: take a photo, record a video, choose photo or video, close, move the flash on, flip the camera,
///   open a capture.
///
/// VoiceOver reads each part as itself, in the order they're laid out: Close, the time recorded while a video records,
/// read when VoiceOver reaches it and never each second, Flash with its mode as the value ("Off", "On", "Auto"), the
/// captures, each as a photo or a video with its place among them, the shutter, "Take photo", with "Record video"
/// among its actions, or in video mode "Record video", Flip, and the choice, "Camera mode", with Photo and Video.
/// Voice Control answers to each by the same words.
///
/// It writes to the log under "ui.capture-controls": at notice as it shows and as it goes; at info each tap on close,
/// the flash, with the mode it chose, flip, each capture opened, by its place, and each choice of photo or video,
/// with the mode, never the app's own. Never a capture or what the camera
/// sees. Its parts write their own: the shutter each photo and video, the captures their loads.
///
/// Don't use it to show photos already taken: that's a ``MediaViewer``. Don't put a camera of the kit's own behind it:
/// the camera is the app's.
///
/// - Made of: the app's preview, ``IconButton``s on the theme's floating surface over media, a ``DurationText`` on the
///   surface over media, the row of pictures a ``ThumbnailStrip`` draws, a ``ShutterButton``, and a segmented
///   `Picker` of each ``CaptureMode`` on the surface over media.
/// - Used by: an app's camera screens, for a photo or a video to send, post or attach.
public struct CaptureControls<Preview: View>: View {
    private let isRecording: Binding<Bool>
    private let mode: Binding<CaptureMode>?
    private let recordingStartedAt: Date?
    private let recordingProgress: Double?
    private let flash: Binding<FlashMode>?
    private let recent: [GalleryItem]
    private let onPhoto: () -> Void
    private let onVideoStart: () -> Void
    private let onVideoStop: () -> Void
    private let onFlip: (() -> Void)?
    private let onOpenRecent: ((GalleryItem.ID) -> Void)?
    private let onClose: (() -> Void)?
    private let preview: Preview

    /// Creates the controls over the app's camera preview.
    ///
    /// - Parameters:
    ///   - isRecording: Whether a video records: the shutter sets it as a hold starts one and as it stops, and the app
    ///     may set it to false to stop one itself.
    ///   - mode: What the shutter's tap takes, a photo or a video, which the choice under it sets; nil, the default,
    ///     shows no choice and takes photos, with a hold for a video.
    ///   - recordingStartedAt: When the video recording now started, as the app's camera says; while it records, the
    ///     time since shows. Nil, the default, shows no time.
    ///   - recordingProgress: How much of the longest video has been recorded, from 0 to 1, for the shutter's ring;
    ///     nil, the default, turns the ring instead.
    ///   - flash: When the flash fires, which its button moves through; nil, the default, shows no flash button.
    ///   - recent: The last captures, newest first; none by default, which shows none.
    ///   - onPhoto: What a tap on the shutter does in photo mode: take a photo.
    ///   - onVideoStart: What a hold on the shutter, its named action, or in video mode a tap, does: start a video.
    ///   - onVideoStop: What lifting the finger, or activating the shutter while it records, does: stop the video.
    ///   - onFlip: What flip does: change between the front and back cameras; nil, the default, shows no flip button.
    ///   - onOpenRecent: What a tap on a capture does, given its identifier in `recent`; nil, the default, shows none.
    ///   - onClose: What close does, such as dismissing the camera; nil, the default, shows no close button.
    ///   - preview: The app's camera preview, which fills the space behind the controls.
    public init(
        isRecording: Binding<Bool>,
        mode: Binding<CaptureMode>? = nil,
        recordingStartedAt: Date? = nil,
        recordingProgress: Double? = nil,
        flash: Binding<FlashMode>? = nil,
        recent: [GalleryItem] = [],
        onPhoto: @escaping () -> Void,
        onVideoStart: @escaping () -> Void,
        onVideoStop: @escaping () -> Void,
        onFlip: (() -> Void)? = nil,
        onOpenRecent: ((GalleryItem.ID) -> Void)? = nil,
        onClose: (() -> Void)? = nil,
        @ViewBuilder preview: () -> Preview
    ) {
        self.isRecording = isRecording
        self.mode = mode
        self.recordingStartedAt = recordingStartedAt
        self.recordingProgress = recordingProgress
        self.flash = flash
        self.recent = recent
        self.onPhoto = onPhoto
        self.onVideoStart = onVideoStart
        self.onVideoStop = onVideoStop
        self.onFlip = onFlip
        self.onOpenRecent = onOpenRecent
        self.onClose = onClose
        self.preview = preview()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The preview, with the controls over it.
    public var body: some View {
        let events = CaptureControlsEvents(log: log)
        let showsModes = CaptureControlsLook.showsModes(hasMode: mode != nil, isRecording: isRecording.wrappedValue)
        preview
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                VStack(spacing: theme.spacing.small) {
                    top(events: events)
                    Spacer(minLength: 0)
                    if let onOpenRecent, !recent.isEmpty {
                        captures(open: onOpenRecent, events: events)
                    }
                    bottom(events: events)
                    if let mode {
                        modes(mode, shows: showsModes, events: events)
                    }
                }
                .padding(theme.spacing.medium)
            }
            .onAppear {
                events.shown()
            }
            .onDisappear {
                events.dismissed()
            }
    }

    /// Close at the leading edge, the flash at the trailing edge, and the time recorded between them.
    private func top(events: CaptureControlsEvents) -> some View {
        HStack(alignment: .center, spacing: theme.spacing.small) {
            Group {
                if let onClose {
                    IconButton(Text(KitWords.close), systemImage: "xmark", style: .floating(over: .media)) {
                        CaptureControlsLook.close(events: events, onClose: onClose)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isRecording.wrappedValue, let recordingStartedAt {
                DurationText(since: recordingStartedAt)
                    .textLook(TextLook(.caption, coloring: .inherited))
                    .padding(.horizontal, theme.spacing.small)
                    .padding(.vertical, theme.spacing.xxSmall)
                    .surface(.overlayOnMedia, in: theme.corners.control)
            }
            Group {
                if let flash {
                    IconButton(
                        Text(CaptureControlsLook.flashWords),
                        systemImage: CaptureControlsLook.symbol(of: flash.wrappedValue),
                        style: .floating(over: .media)
                    ) {
                        CaptureControlsLook.cycleFlash(flash, events: events)
                    }
                    .viewAccessibility(CaptureControlsLook.flashAccessibility(flash.wrappedValue))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The last captures, scrolling sideways from the leading edge.
    private func captures(open: @escaping (GalleryItem.ID) -> Void, events: CaptureControlsEvents) -> some View {
        let metrics = ThumbnailStripMetrics(theme.components.thumbnailStrip, in: theme)
        let recent = recent
        return ThumbnailRow(items: recent, selection: nil, side: metrics.side, spacing: metrics.spacing) { index in
            CaptureControlsLook.openRecent(index, in: recent, events: events, onOpenRecent: open)
        }
    }

    /// The shutter in the middle, with flip at its trailing side.
    private func bottom(events: CaptureControlsEvents) -> some View {
        HStack(alignment: .center, spacing: theme.spacing.small) {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: 0)
            ShutterButton(
                isRecording: isRecording,
                mode: mode?.wrappedValue ?? .photo,
                recordingProgress: recordingProgress,
                onPhoto: onPhoto,
                onVideoStart: onVideoStart,
                onVideoStop: onVideoStop
            )
            Group {
                if let onFlip {
                    IconButton(
                        Text(KitWords.flip),
                        systemImage: "arrow.triangle.2.circlepath.camera",
                        style: .floating(over: .media)
                    ) {
                        CaptureControlsLook.flip(events: events, onFlip: onFlip)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    /// Photo and Video under the shutter, on the surface over media; where it doesn't show, as while a video records,
    /// hidden from sight, touch and VoiceOver, its place kept.
    private func modes(_ mode: Binding<CaptureMode>, shows: Bool, events: CaptureControlsEvents) -> some View {
        Picker(selection: CaptureControlsLook.modeBinding(mode, events: events)) {
            ForEach(CaptureMode.allCases, id: \.self) { mode in
                Text(CaptureControlsLook.name(of: mode)).tag(mode)
            }
        } label: {
            Text(CaptureControlsLook.modesName)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        // The system's segments draw a Devanagari vowel sign a little past their leading edge.
        .textMarkRoom(.horizontal)
        .fixedSize()
        .padding(theme.spacing.xxSmall)
        .surface(.overlayOnMedia, in: theme.corners.control)
        .opacity(shows ? 1 : 0)
        .disabled(!shows)
        .viewAccessibility(CaptureControlsLook.modesAccessibility(isShown: shows))
    }
}

#Preview {
    @Previewable @State var isRecording = false
    @Previewable @State var mode = CaptureMode.photo
    @Previewable @State var flash = FlashMode.automatic
    CaptureControls(
        isRecording: $isRecording,
        mode: $mode,
        recordingStartedAt: .now,
        flash: $flash,
        recent: (0..<3).map { GalleryItem(id: "\($0)", image: nil) },
        onPhoto: {},
        onVideoStart: {},
        onVideoStop: {},
        onFlip: {},
        onOpenRecent: { _ in },
        onClose: {},
        preview: { MediaBackdrop { Color.clear } }
    )
    .frame(width: 390, height: 700)
    .theme(.glass)
}
