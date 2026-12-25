import NamusKitCore
import SwiftUI

/// The bar a composer shows in place of its text field while a voice message records, then while it's on hold: how
/// long it has run, its levels, and the buttons that delete, pause, go on with or send it.
///
/// The app's recorder records and keeps the time; the bar shows the ``RecordingPhase`` the app gives it. Held, a
/// finger is on the composer's ``SendButton``, so the bar shows the time and that sliding away cancels. Locked, it
/// shows the levels as they arrive and its buttons. On hold, it shows the app's player of what's recorded so far after
/// the ring that marks the hold, or the levels and the length where the app gives none.
///
/// ```swift
/// if let phase = recorder.phase {
///     RecordingBar(phase: phase, levels: recorder.levels) {
///         recorder.discard()
///     } onPause: {
///         recorder.pause()
///     } onResume: {
///         recorder.resume()
///     } preview: {
///         VoiceClipPlayer(levels: recorder.levels, duration: recorder.length, state: player.state,
///                         position: $player.position) { player.play() } onPause: { player.pause() }
///     }
/// }
/// ```
///
/// - States: held, with the time and the hint to slide away; locked, with the levels as they arrive; on hold, with the
///   app's player or the recorded levels and length. A dot in danger's colours shows while it records, and a ring
///   while it's on hold, beside the app's player too, so the state shows by shape as well as colour.
/// - Interactions: Delete, and Pause or Resume and Send where the app gives them, each runs the app's action. The
///   composer's send button sends a recording too, so give `onSend` only where the bar stands without one, as on a
///   profile's voice prompt.
///
/// VoiceOver reads the status as one element, "Recording" or "Recording paused", with the time as its value; a running
/// time is read when it's focused, never announced each second. Beside the app's player, the ring reads "Recording
/// paused" alone, and the player reads the length. The slide hint is silent: it names a gesture, and the
/// send button's own actions send and cancel. Each button is named by what it does to the recording, "Delete
/// recording", "Pause Recording", "Resume Recording", "Send". The buttons go under the status, Delete at the leading
/// edge and Send at the trailing one, mirrored in right-to-left languages, so they keep their room at the largest
/// text sizes; at accessibility text sizes the hint, the levels or the app's player go under the status too. Its
/// padding and spacing come from ``RecordingBarTokens``.
///
/// It writes to the log under "ui.recording-bar": at debug its phase as it shows and as the phase changes, and as it
/// goes; at info each button, Send with the band of the recording's length. Never the recording, its levels or its
/// exact length. The app's player writes its own.
///
/// Don't use it to play a voice message that was sent or received: that's ``VoiceClipPlayer``.
///
/// - Made of: an ``IndicatorDot``, a ``DurationText``, ``WaveformBars``, ``Icon``s and a text role for the hint,
///   ``IconButton``s, and the app's player, on the bar's surface.
/// - Used by: an app's composer while a voice message records.
public struct RecordingBar<Preview: View>: View {
    private let phase: RecordingPhase
    private let levels: [Double]
    private let actions: RecordingBarActions
    private let hasPreview: Bool
    private let preview: Preview

    /// Creates a recording bar that shows the app's player while the recording is on hold.
    ///
    /// - Parameters:
    ///   - phase: Where the recording is.
    ///   - levels: The loudness so far, oldest first, each from 0 to 1; none by default.
    ///   - onDelete: Throws the recording away.
    ///   - onPause: Puts the recording on hold; nil, the default, for no Pause button.
    ///   - onResume: Goes on recording after a hold; nil, the default, for no Resume button.
    ///   - onSend: Sends the recording; nil, the default, where the composer's send button sends it.
    ///   - preview: The app's player of what's recorded, shown while the recording is on hold.
    public init(
        phase: RecordingPhase,
        levels: [Double] = [],
        onDelete: @escaping () -> Void,
        onPause: (() -> Void)? = nil,
        onResume: (() -> Void)? = nil,
        onSend: (() -> Void)? = nil,
        @ViewBuilder preview: () -> Preview
    ) {
        self.phase = phase
        self.levels = levels
        actions = RecordingBarActions(onDelete: onDelete, onPause: onPause, onResume: onResume, onSend: onSend)
        hasPreview = true
        self.preview = preview()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = RecordingBarMetrics(theme.components.recordingBar, in: theme)
        let buttons = RecordingBarLook.buttons(
            for: phase,
            canPause: actions.onPause != nil,
            canResume: actions.onResume != nil,
            canSend: actions.onSend != nil
        )
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            line {
                if case .paused = phase, hasPreview {
                    RecordingPausedMark()
                    preview
                } else {
                    RecordingStatus(phase: phase)
                    switch phase {
                    case .held:
                        RecordingSlideHint()
                    case .locked:
                        WaveformBars(liveLevels: levels)
                    case .paused:
                        WaveformBars(levels: levels)
                    }
                }
            }
            if !buttons.isEmpty {
                HStack(spacing: metrics.spacing) {
                    ForEach(buttons, id: \.self) { button in
                        IconButton(button.title, systemImage: button.systemImage, style: button.style) {
                            let events = RecordingBarEvents(log: log)
                            RecordingBarLook.tap(button, phase: phase, now: .now, events: events, actions: actions)
                        }
                        .frame(maxWidth: .infinity, alignment: RecordingBarLook.alignment(of: button, in: buttons))
                    }
                }
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(SurfaceRequest(role: .bar))
        .logsShowing(RecordingBarSummary(phase), as: RecordingBarEvents.self)
    }
}

extension RecordingBar where Preview == EmptyView {
    /// Creates a recording bar that shows the recorded levels and length while the recording is on hold.
    ///
    /// - Parameters:
    ///   - phase: Where the recording is.
    ///   - levels: The loudness so far, oldest first, each from 0 to 1; none by default.
    ///   - onDelete: Throws the recording away.
    ///   - onPause: Puts the recording on hold; nil, the default, for no Pause button.
    ///   - onResume: Goes on recording after a hold; nil, the default, for no Resume button.
    ///   - onSend: Sends the recording; nil, the default, where the composer's send button sends it.
    public init(
        phase: RecordingPhase,
        levels: [Double] = [],
        onDelete: @escaping () -> Void,
        onPause: (() -> Void)? = nil,
        onResume: (() -> Void)? = nil,
        onSend: (() -> Void)? = nil
    ) {
        self.phase = phase
        self.levels = levels
        actions = RecordingBarActions(onDelete: onDelete, onPause: onPause, onResume: onResume, onSend: onSend)
        hasPreview = false
        preview = EmptyView()
    }
}

/// The dot and the time: a filled dot while the recording runs and a ring on hold, and the time named for VoiceOver.
private struct RecordingStatus: View {
    let phase: RecordingPhase

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xSmall) {
            IndicatorDot(isActive: RecordingBarLook.isRecording(phase), tone: .danger)
            DurationText(RecordingBarLook.time(of: phase), spokenName: RecordingBarLook.statusWords(phase))
                .textRole(.body)
                .monospacedDigit()
        }
        .fixedSize()
    }
}

/// The ring beside the app's player while the recording is on hold: the state by shape, as the status shows it
/// without a player, read as "Recording paused"; the player shows and reads the length.
private struct RecordingPausedMark: View {
    var body: some View {
        HStack(spacing: 0) {
            IndicatorDot(isActive: false, tone: .danger)
        }
        .viewAccessibility(RecordingBarLook.pausedAccessibility)
    }
}

/// The hint while a finger holds the send button: slide towards the leading edge to cancel, or up to lock. Silent for
/// VoiceOver, which starts a locked recording instead.
private struct RecordingSlideHint: View {
    var body: some View {
        HStack {
            Icon(systemImage: "chevron.backward", textStyle: .subheadline)
            Text(RecordingBarLook.slideToCancel)
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Icon(systemImage: "lock", textStyle: .subheadline)
        }
        .viewAccessibility(RecordingBarLook.hintAccessibility)
    }
}

#Preview("Recording bar") {
    ThemesPreview {
        VStack(spacing: 0) {
            RecordingBar(phase: .held(since: .now.addingTimeInterval(-4)), onDelete: {})
            RecordingBar(
                phase: .locked(since: .now.addingTimeInterval(-12)),
                levels: [0.1, 0.5, 0.9, 0.4, 0.2, 0.7],
                onDelete: {},
                onPause: {}
            )
            RecordingBar(
                phase: .paused(length: .seconds(21)),
                levels: [0.1, 0.5, 0.9, 0.4, 0.2, 0.7],
                onDelete: {},
                onResume: {},
                onSend: {}
            )
        }
    }
}
