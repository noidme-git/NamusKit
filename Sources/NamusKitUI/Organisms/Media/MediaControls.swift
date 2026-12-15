import NamusKitCore
import SwiftUI

/// The controls over a video or a piece of audio as it plays: play and pause, where it's playing, which a person
/// scrubs, the time played and the whole length, or the time still to play, and, where the app offers them, mute and
/// picture in picture.
///
/// The app plays it: it reports the player's state and position, and the controls hand back what people ask for. Lay
/// them over the video's lower edge; the app shows and hides them, as a viewer does when a person taps the video.
///
/// ```swift
/// video
///     .overlay(alignment: .bottom) {
///         MediaControls(
///             state: player.state,
///             position: $player.position,
///             duration: clip.duration,
///             isMuted: $player.isMuted
///         ) {
///             player.play()
///         } onPause: {
///             player.pause()
///         } onPictureInPicture: {
///             player.startPictureInPicture()
///         }
///     }
/// ```
///
/// - States: the six of ``PlaybackState``: a play button while idle, paused or ended; a pause button while playing; the
///   kit's turning ring while loading; a "Try Again" button in the danger tone once it failed, when the position can't
///   move. With no length yet, the position can't move either.
/// - Interactions: play and pause; a drag along the position moves it, by whole seconds, and the player seeks once,
///   where it's let go, while the time follows the finger; mute and picture in picture. Each button floats on the
///   theme's surface over media, and the position and times sit on that surface too, so they read on any frame. The
///   time after the position is the whole length, or, where the app asks, the time still to play, "-0:50", which
///   follows the finger too and rounds up, so it and the time played add up to the length. The position fills from
///   the leading edge, the right in right-to-left languages. At accessibility text sizes the position spans the width
///   over a row of the buttons.
///
/// VoiceOver reads the buttons by their names, Play or Pause, Try Again, Mute or Unmute, and Picture in Picture, and
/// the position as one adjustable element: "Playback position, 12 seconds of 1 minute, 2 seconds", a swipe up or down
/// moving it 5 seconds, as an arrow key does. The times beside it are left out, as the position says them. When it
/// can't play it announces "Couldn't play". ``MediaControlsTokens`` change the spacing and the step.
///
/// It writes to the log under "ui.media-controls": at info, play, pause and try again, a seek with the band of where it
/// went (under 10 seconds, under a minute, under 5 minutes, longer), mute turned on or off, and picture in picture; at
/// debug, each change of state; at warning, playback that failed. Its buttons write their taps, and its position its
/// adjustments, under their own categories. Never what plays, its exact position or its length.
///
/// Don't use it for a voice message, which has its waveform: that's ``VoiceClipPlayer``.
///
/// - Made of: a playback button, an ``IconButton`` with ``RingProgressViewStyle``'s ring while loading; a one-value
///   ``RangeSlider`` with two ``DurationText``s on the theme's surface over media; and ``IconButton``s to mute and for
///   picture in picture.
/// - Used by: an app's video and audio players, and its media viewers.
public struct MediaControls: View {
    private let state: PlaybackState
    private let position: Binding<Duration>
    private let duration: Duration
    private let isMuted: Binding<Bool>?
    private let showsTimeRemaining: Bool
    private let onPlay: () -> Void
    private let onPause: () -> Void
    private let onPictureInPicture: (() -> Void)?

    /// Creates the controls.
    ///
    /// - Parameters:
    ///   - state: The player's state.
    ///   - position: Where it's playing; the controls set it where a person moves it, by whole seconds.
    ///   - duration: Its whole length; zero while the player doesn't know it.
    ///   - isMuted: Whether its sound is off, which the mute button turns off and on; nil for no mute button, as for a
    ///     video without sound.
    ///   - showsTimeRemaining: Whether the time after the position is the time still to play, "-0:50", rather than
    ///     the whole length, the default.
    ///   - onPlay: Plays, or tries again after a failure.
    ///   - onPause: Pauses.
    ///   - onPictureInPicture: Starts picture in picture; nil for no button, where the player can't.
    public init(
        state: PlaybackState,
        position: Binding<Duration>,
        duration: Duration,
        isMuted: Binding<Bool>? = nil,
        showsTimeRemaining: Bool = false,
        onPlay: @escaping () -> Void,
        onPause: @escaping () -> Void,
        onPictureInPicture: (() -> Void)? = nil
    ) {
        self.state = state
        self.position = position
        self.duration = duration
        self.isMuted = isMuted
        self.showsTimeRemaining = showsTimeRemaining
        self.onPlay = onPlay
        self.onPause = onPause
        self.onPictureInPicture = onPictureInPicture
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// Where a person is moving the position to, while they move it; nil when it follows the player.
    @State private var scrub: Double?

    /// The controls.
    public var body: some View {
        let tokens = theme.components.mediaControls
        let spacing = tokens.spacing(in: theme)
        Group {
            if theme.stacksContent {
                VStack(spacing: spacing) {
                    scrubber(stacked: true, stepsPerMove: tokens.resolvedSkipSeconds)
                    HStack(spacing: spacing) {
                        playback
                        Spacer(minLength: 0)
                        buttons
                    }
                }
            } else {
                HStack(spacing: spacing) {
                    playback
                    scrubber(stacked: false, stepsPerMove: tokens.resolvedSkipSeconds)
                    buttons
                }
            }
        }
        .onChange(of: state) { previous, state in
            stateChanged(from: previous, to: state)
        }
    }

    /// The play, pause or try again button, or the ring while it loads.
    private var playback: some View {
        PlaybackButton(
            state: state,
            backdrop: .media,
            play: { MediaControlsLook.play(state: state, events: events, onPlay: onPlay) },
            pause: { MediaControlsLook.pause(events: events, onPause: onPause) }
        )
    }

    /// The mute and picture in picture buttons, where the app offers them.
    @ViewBuilder
    private var buttons: some View {
        if let isMuted {
            IconButton(
                title: Text(MediaControlsLook.muteName(isMuted: isMuted.wrappedValue)),
                systemImage: MediaControlsLook.muteSymbol(isMuted: isMuted.wrappedValue),
                style: .floating(over: .media),
                role: nil
            ) {
                MediaControlsLook.toggleMute(isMuted, events: events)
            }
        }
        if let onPictureInPicture {
            IconButton(
                title: Text(MediaControlsLook.pictureInPictureName),
                systemImage: "pip.enter",
                style: .floating(over: .media),
                role: nil
            ) {
                MediaControlsLook.pictureInPicture(events: events, onPictureInPicture: onPictureInPicture)
            }
        }
    }

    /// The position and the times, `stacked` at accessibility text sizes; a swipe moves it `stepsPerMove` seconds.
    private func scrubber(stacked: Bool, stepsPerMove: Int) -> some View {
        let shown = scrub.map { Duration.seconds($0) } ?? position.wrappedValue
        let slider = RangeSlider(
            Text(MediaControlsLook.positionName),
            value: Binding(
                get: { scrub ?? MediaControlsLook.seconds(position.wrappedValue) },
                set: { scrub = $0 }
            ),
            in: MediaControlsLook.bounds(duration: duration),
            step: 1,
            format: PlaybackPositionFormat(duration: duration),
            part: RangeSliderPart(stepsPerMove: stepsPerMove) { settled in
                scrub = nil
                MediaControlsLook.seek(position, to: settled, events: events)
            }
        )
        .disabled(!MediaControlsLook.isSeekable(state: state, duration: duration))
        let trailing = MediaControlsLook.trailingTime(
            shown: shown,
            duration: duration,
            showsTimeRemaining: showsTimeRemaining
        )
        return MediaControlsScrubber(elapsed: shown, trailing: trailing, isStacked: stacked) {
            slider
        }
    }

    /// Events written to the log around it.
    private var events: MediaControlsEvents {
        MediaControlsEvents(log: log)
    }

    /// Writes a change of state, and says when it can't play.
    private func stateChanged(from previous: PlaybackState, to state: PlaybackState) {
        events.stateChanged(state)
        guard state == .failed, previous != .failed else { return }
        events.playbackFailed()
        var words = KitWords.couldNotPlay
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// The position with the time played before it and the whole length, or the time still to play, after it, on the
/// theme's surface over media; at accessibility text sizes the times sit under the position, at either end. VoiceOver
/// hears the times through the position, which says both.
private struct MediaControlsScrubber<Slider: View>: View {
    let elapsed: Duration
    let trailing: MediaControlsLook.TrailingTime
    let isStacked: Bool
    @ViewBuilder let slider: Slider

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Group {
            if isStacked {
                VStack(spacing: theme.spacing.xxSmall) {
                    slider
                    HStack {
                        time(elapsed)
                        Spacer(minLength: theme.spacing.small)
                        trailingTime
                    }
                }
            } else {
                HStack(spacing: theme.spacing.small) {
                    time(elapsed)
                    slider
                    trailingTime
                }
            }
        }
        .padding(.horizontal, theme.spacing.small)
        .padding(.vertical, theme.spacing.xxSmall)
        .surface(.overlayOnMedia, in: theme.corners.control)
    }

    /// `length` in the surface's colour, as a caption, left out by VoiceOver.
    private func time(_ length: Duration) -> some View {
        DurationText(length)
            .textLook(TextLook(.caption, coloring: .inherited))
            .viewAccessibility(.hidden)
    }

    /// The whole length, or the time still to play after its minus sign, with digits all one width, as the time
    /// played has; left out by VoiceOver, as the times are.
    @ViewBuilder
    private var trailingTime: some View {
        switch trailing {
        case .length(let length):
            time(length)
        case .remaining(let remaining):
            Text(remaining, format: DurationFormat.RemainingStyle())
                .monospacedDigit()
                .textLook(TextLook(.caption, coloring: .inherited))
                .viewAccessibility(.hidden)
        }
    }
}

#Preview("Media controls") {
    @Previewable @State var position = Duration.seconds(12)
    @Previewable @State var isMuted = false
    ThemesPreview {
        MediaBackdrop {
            VStack(spacing: 16) {
                MediaControls(
                    state: .playing,
                    position: $position,
                    duration: .seconds(62),
                    isMuted: $isMuted,
                    onPlay: {},
                    onPause: {},
                    onPictureInPicture: {}
                )
                MediaControls(state: .paused, position: $position, duration: .seconds(62), showsTimeRemaining: true) {
                } onPause: {}
                MediaControls(state: .loading, position: .constant(.zero), duration: .seconds(62)) {} onPause: {}
                MediaControls(state: .failed, position: $position, duration: .seconds(62)) {} onPause: {}
            }
            .frame(width: 320)
        }
    }
}
