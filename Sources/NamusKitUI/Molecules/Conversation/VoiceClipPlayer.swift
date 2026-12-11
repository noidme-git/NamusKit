import Accessibility
import NamusKitCore
import SwiftUI

/// A voice message, a voice prompt on a profile or a spoken introduction: play and pause, the clip's loudness to move
/// through by touch, the time, and the speed.
///
/// The app plays the clip: it reports the player's state and position, and the view hands back what people ask for.
///
/// ```swift
/// VoiceClipPlayer(
///     levels: clip.levels,
///     duration: clip.duration,
///     state: player.state,
///     position: $player.position,
///     rate: $player.rate,
///     isPlayed: clip.isPlayed,
///     speaker: Avatar(sender.name, image: sender.photo)
/// ) {
///     player.play(clip)
/// } onPause: {
///     player.pause()
/// }
/// ```
///
/// - States: the six of ``PlaybackState``: a play button while idle, paused or ended; a pause button while playing; a
///   turning ring while loading; a "Try Again" button once it failed. Played or not: the microphone is filled in the
///   accent until the clip is played, and an outline in the colour for marks after, so it shows by shape as well as
///   colour. Live, for a clip still arriving: a "Live" badge, and no seeking past what has arrived.
/// - Interactions: play and pause; a tap or a sideways drag on the waveform moves the position there, by whole seconds;
///   the speed chip steps through 1×, 1.5× and 2×. The time shows the position once the clip has started, its length
///   before. The bars fill from the leading edge, the right in right-to-left languages. At accessibility text sizes
///   its parts stack: the button over the waveform, and the time, the badge and the chip under one another.
///   ``VoiceClipPlayerTokens`` change the speeds and the step.
///
/// VoiceOver reads it as one adjustable element: "Voice message, 42 seconds", or "Live voice message, 8 seconds" for
/// one still arriving, then its state: "Not played", "12 seconds played", "In progress" while it loads, or "Couldn't
/// play" once it failed, when a double tap tries again. A swipe up or down moves it 5 seconds, a double tap plays or
/// pauses it, and "Change speed" is among its actions. Voice Control answers to "Voice message" and to "Play" or
/// "Pause". A hardware keyboard moves through it with the arrow keys, with the theme's focus ring. When a clip can't
/// be played it also announces "Couldn't play". The time never announces itself as it runs.
///
/// It writes to the log under "ui.voice-clip-player": at info, play, pause and try again tapped, a seek with the band
/// of where it went (under 10 seconds, under a minute, under 5 minutes, longer) and a speed change, as a percentage;
/// at debug, each change of state; at warning, a clip that failed to load. Never the clip, its exact length or who
/// spoke it.
///
/// Don't use it for music or a video's sound with their own controls; it's for short spoken clips.
///
/// - Made of: an ``IconButton`` to play and pause, a progress view with ``RingProgressViewStyle`` while loading,
///   ``WaveformBars``, a ``DurationText``, a ``Chip`` for the speed, a ``Badge`` for a live clip, and the speaker's
///   ``Avatar`` with a microphone ``Icon``.
/// - Used by: an app's voice message bubbles, profiles and introductions.
public struct VoiceClipPlayer: View {
    private let levels: [Double]
    private let duration: Duration
    private let state: PlaybackState
    private let position: Binding<Duration>
    private let rate: Binding<Double>
    private let isPlayed: Bool
    private let isLive: Bool
    private let speaker: Avatar?
    private let onPlay: () -> Void
    private let onPause: () -> Void

    /// Creates a voice clip player.
    ///
    /// - Parameters:
    ///   - levels: The clip's loudness over its length, each from 0 to 1, in any number.
    ///   - duration: The clip's length, or what has arrived of a live one.
    ///   - state: Where the app's player is.
    ///   - position: How far into the clip the player is; the view sets it when people move through the clip.
    ///   - rate: The playback speed, such as 1.5; the view sets it when people change the speed.
    ///   - isPlayed: Whether the person has played the clip.
    ///   - isLive: Whether the clip is still arriving; false by default.
    ///   - speaker: The speaker's avatar, with a microphone over it; none by default.
    ///   - onPlay: What play and try again do.
    ///   - onPause: What pause does.
    public init(
        levels: [Double],
        duration: Duration,
        state: PlaybackState,
        position: Binding<Duration>,
        rate: Binding<Double>,
        isPlayed: Bool,
        isLive: Bool = false,
        speaker: Avatar? = nil,
        onPlay: @escaping () -> Void,
        onPause: @escaping () -> Void
    ) {
        self.levels = levels
        self.duration = duration
        self.state = state
        self.position = position
        self.rate = rate
        self.isPlayed = isPlayed
        self.isLive = isLive
        self.speaker = speaker
        self.onPlay = onPlay
        self.onPause = onPause
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log

    /// The clip's length in whole seconds, the last position people can move to.
    private var lastSecond: Int {
        VoiceClipPlayerLook.seconds(duration)
    }

    /// The position in whole seconds, kept within the clip.
    private var second: Int {
        min(VoiceClipPlayerLook.seconds(position.wrappedValue), lastSecond)
    }

    /// The player.
    public var body: some View {
        let tokens = theme.components.voiceClipPlayer
        let spacing = tokens.spacing(in: theme)
        // At accessibility text sizes the parts stack, so the waveform, the time and the chip keep their room.
        let layout = theme.stacksContent
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
        layout {
            HStack(spacing: spacing) {
                if let speaker {
                    speaker
                        .overlay(alignment: .bottomTrailing) {
                            VoiceClipMicrophone(isPlayed: isPlayed)
                        }
                }
                VoiceClipControl(state: state, play: { play(source: .tap) }, pause: { pause(source: .tap) })
            }
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                WaveformBars(levels: levels, progress: VoiceClipPlayerLook.progress(second, of: lastSecond))
                    .takesPositionTouches(
                        0...lastSecond,
                        current: second,
                        tapped: { seek(to: $0) },
                        scrubbed: { position.wrappedValue = .seconds($0) },
                        ended: { seek(to: $0.to) }
                    )
                    .steppedByArrowKeys(isEnabled: isEnabled, in: theme.corners.smallControl) { direction in
                        step(direction)
                    }
                VoiceClipDetails(
                    time: VoiceClipPlayerLook.shownTime(position: second, duration: duration, state: state),
                    rate: rate.wrappedValue,
                    isPlayed: isPlayed,
                    isLive: isLive,
                    showsMicrophone: speaker == nil,
                    changeRate: changeRate
                )
            }
        }
        .viewAccessibility(accessibility) { (action: VoiceClipPlayerLook.Action) in
            perform(action)
        }
        .haptic(.selection, trigger: rate.wrappedValue)
        .onChange(of: state) { previous, state in
            stateChanged(from: previous, to: state)
        }
    }

    /// What VoiceOver hears of the player now.
    private var accessibility: ViewAccessibility {
        VoiceClipPlayerLook.accessibility(
            duration: duration,
            position: .seconds(second),
            state: state,
            isPlayed: isPlayed,
            isLive: isLive
        )
    }

    /// Runs an accessibility action.
    private func perform(_ action: VoiceClipPlayerLook.Action) {
        switch action {
        case .togglePlayback:
            if state == .playing {
                pause(source: .accessibility)
            } else {
                play(source: .accessibility)
            }
        case .step(let direction):
            step(direction)
        case .changeSpeed:
            changeRate()
        }
    }

    /// Plays, or tries again after a failure.
    private func play(source: VoiceClipPlayerEvents.Source) {
        Self.play(state: state, source: source, events: VoiceClipPlayerEvents(log: log), onPlay: onPlay)
    }

    /// Pauses.
    private func pause(source: VoiceClipPlayerEvents.Source) {
        VoiceClipPlayerEvents(log: log).pauseTapped(source: source)
        onPause()
    }

    /// Moves the position the tokens' step in `direction`, from VoiceOver or the keyboard.
    private func step(_ direction: StepDirection) {
        guard isEnabled else { return }
        let step = theme.components.voiceClipPlayer.resolvedSkipSeconds
        seek(to: VoiceClipPlayerLook.stepped(second, direction, by: step, lastSecond: lastSecond))
    }

    /// Moves the position to `seconds`, and writes where it went.
    private func seek(to seconds: Int) {
        Self.seek(position, to: seconds, events: VoiceClipPlayerEvents(log: log))
    }

    /// Steps the speed to the next of the tokens' speeds.
    private func changeRate() {
        let rates = theme.components.voiceClipPlayer.resolvedRates
        Self.changeRate(rate, among: rates, events: VoiceClipPlayerEvents(log: log))
    }

    /// Writes a change of state, and announces a clip that failed.
    private func stateChanged(from previous: PlaybackState, to state: PlaybackState) {
        let events = VoiceClipPlayerEvents(log: log)
        events.stateChanged(state)
        guard state == .failed, previous != .failed else { return }
        events.loadFailed()
        var words = VoiceClipPlayerLook.couldNotPlay
        words.locale = locale
        AccessibilityNotification.Announcement(String(localized: words)).post()
    }

    /// What play does in `state`: try again after a failure, else play; written to `events`, then `onPlay` runs.
    static func play(
        state: PlaybackState,
        source: VoiceClipPlayerEvents.Source,
        events: VoiceClipPlayerEvents,
        onPlay: () -> Void
    ) {
        if state == .failed {
            events.retryTapped(source: source)
        } else {
            events.playTapped(source: source)
        }
        onPlay()
    }

    /// What a seek does: sets `position` to `seconds` and writes the band it went to.
    static func seek(_ position: Binding<Duration>, to seconds: Int, events: VoiceClipPlayerEvents) {
        position.wrappedValue = .seconds(seconds)
        events.seeked(to: DurationBand(seconds: seconds))
    }

    /// What the speed chip does: steps `rate` to the next of `rates` and writes it.
    static func changeRate(_ rate: Binding<Double>, among rates: [Double], events: VoiceClipPlayerEvents) {
        let next = VoiceClipPlayerLook.nextRate(after: rate.wrappedValue, in: rates)
        rate.wrappedValue = next
        events.rateChanged(to: next)
    }
}

/// The play, pause or try again button, or the ring while the clip loads.
private struct VoiceClipControl: View {
    let state: PlaybackState
    let play: () -> Void
    let pause: () -> Void

    var body: some View {
        switch state {
        case .loading:
            ProgressView()
                .progressViewStyle(.ring)
                .controlSize(.small)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        case .playing:
            IconButton(
                title: Text(VoiceClipPlayerLook.pauseName),
                systemImage: "pause.fill",
                style: .borderless,
                role: nil
            ) {
                pause()
            }
        case .failed:
            IconButton(
                title: Text(KitWords.tryAgain),
                systemImage: "arrow.clockwise",
                style: .borderless(.danger),
                role: nil
            ) {
                play()
            }
        case .idle, .paused, .ended:
            IconButton(
                title: Text(VoiceClipPlayerLook.playName),
                systemImage: "play.fill",
                style: .borderless,
                role: nil
            ) {
                play()
            }
        }
    }
}

/// The row under the waveform: the microphone where no avatar carries it, the time, a "Live" badge, and the speed chip
/// at the trailing edge; at accessibility text sizes they stack, so none is squeezed.
private struct VoiceClipDetails: View {
    let time: Duration
    let rate: Double
    let isPlayed: Bool
    let isLive: Bool
    let showsMicrophone: Bool
    let changeRate: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.stacksContent
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: theme.spacing.xxSmall))
            : AnyLayout(HStackLayout(spacing: theme.spacing.xSmall))
        layout {
            HStack(spacing: theme.spacing.xSmall) {
                if showsMicrophone {
                    VoiceClipMicrophone(isPlayed: isPlayed)
                }
                DurationText(time)
                    .textRole(.caption)
            }
            if isLive {
                Badge(Text(VoiceClipPlayerLook.live), tone: .danger)
            }
            if !theme.stacksContent {
                Spacer(minLength: 0)
            }
            Button(action: changeRate) {
                Chip(VoiceClipPlayerLook.rateText(rate))
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
        }
    }
}

/// The microphone that says whether the clip was played: filled in the accent until it is, an outline in the colour
/// for marks after.
private struct VoiceClipMicrophone: View {
    let isPlayed: Bool

    var body: some View {
        let look = VoiceClipPlayerLook.microphone(isPlayed: isPlayed)
        Icon(systemImage: look.systemImage, coloring: look.coloring, textStyle: .caption)
    }
}

#Preview("Voice clip player") {
    let levels = (0..<40).map { abs(sin(Double($0) / 3)) }
    ThemesPreview {
        ForEach([PlaybackState.idle, .loading, .playing, .paused, .ended], id: \.self) { state in
            VoiceClipPlayer(
                levels: levels,
                duration: .seconds(42),
                state: state,
                position: .constant(state == .idle || state == .loading ? .zero : .seconds(12)),
                rate: .constant(state == .playing ? 1.5 : 1),
                isPlayed: state != .idle,
                speaker: state == .playing ? Avatar("Ada Lovelace") : nil,
                onPlay: {},
                onPause: {}
            )
        }
        VoiceClipPlayer(
            levels: levels,
            duration: .seconds(8),
            state: .failed,
            position: .constant(.zero),
            rate: .constant(1),
            isPlayed: false,
            isLive: true,
            onPlay: {},
            onPause: {}
        )
    }
}
