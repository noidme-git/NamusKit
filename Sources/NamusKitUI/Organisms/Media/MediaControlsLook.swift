import NamusKitCore
import SwiftUI

/// A player's controls' rules and what VoiceOver hears of them: pure value code, and the seams its buttons and its
/// scrubber call, which write what a person asked for to the events they're given.
enum MediaControlsLook {
    /// The scrubber's bounds: from the start to the length, in whole seconds, rounded down; none for no length.
    static func bounds(duration: Duration) -> ClosedRange<Double> {
        0...TokenSafety.seconds(duration).rounded(.down)
    }

    /// Whether a person can move the position: there's a length to move through, and it hasn't failed.
    static func isSeekable(state: PlaybackState, duration: Duration) -> Bool {
        state != .failed && bounds(duration: duration).upperBound > 0
    }

    /// What the time after the position shows.
    enum TrailingTime: Hashable {
        /// The whole length.
        case length(Duration)
        /// The time still to play, in whole seconds: the length less the time shown, never below zero.
        case remaining(Duration)
    }

    /// What the time after the position shows, with `shown` played of `duration`: the time still to play where
    /// `showsTimeRemaining`, else the whole length.
    ///
    /// Both times show whole seconds, rounded down, so the time still to play is the length's whole seconds less the
    /// time played's: the two times shown add up to the length, as 0:12 and -0:50 do for 1:02, whatever fractions of a
    /// second the player gives.
    static func trailingTime(shown: Duration, duration: Duration, showsTimeRemaining: Bool) -> TrailingTime {
        guard showsTimeRemaining else { return .length(duration) }
        return .remaining(.seconds(max(duration.components.seconds - shown.components.seconds, 0)))
    }

    /// What VoiceOver hears of the scrubber at `position` of `duration`: one adjustable element, "Playback position",
    /// with "12 seconds of 1 minute, 2 seconds" as its value, the thumb of a part ``RangeSlider`` gives.
    static func positionAccessibility(position: Duration, duration: Duration) -> ViewAccessibility {
        RangeSliderLook.thumbAccessibility(
            .value,
            title: Text(positionName),
            value: TokenSafety.seconds(position).rounded(),
            format: PlaybackPositionFormat(duration: duration)
        )
    }

    /// "Mute", or "Unmute" while the sound is off: the name of the button that turns it off or on.
    static func muteName(isMuted: Bool) -> LocalizedStringResource {
        isMuted ? KitWords.unmute : KitWords.mute
    }

    /// The mute button's symbol: a speaker with waves while the sound is on, crossed out while it's off.
    static func muteSymbol(isMuted: Bool) -> String {
        isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
    }

    // MARK: - What the controls do

    /// What the play button does in `state`: try again after a failure, else play; written to `events`, then `onPlay`
    /// runs.
    static func play(state: PlaybackState, events: MediaControlsEvents, onPlay: () -> Void) {
        if state == .failed {
            events.retryTapped()
        } else {
            events.playTapped()
        }
        onPlay()
    }

    /// What the pause button does: written to `events`, then `onPause` runs.
    static func pause(events: MediaControlsEvents, onPause: () -> Void) {
        events.pauseTapped()
        onPause()
    }

    /// What a scrub that settled at `seconds` does: moves `position` there and writes the band it went to, unless it
    /// settled where the position already is, rounded as the scrubber rounds it, as a tap on the thumb does.
    static func seek(_ position: Binding<Duration>, to seconds: Double, events: MediaControlsEvents) {
        let target = max(seconds.rounded(), 0)
        guard target != TokenSafety.seconds(position.wrappedValue).rounded() else { return }
        position.wrappedValue = .seconds(target)
        events.seeked(to: DurationBand(seconds: Int(target)))
    }

    /// What the mute button does: turns the sound off, or on again, and writes which.
    static func toggleMute(_ isMuted: Binding<Bool>, events: MediaControlsEvents) {
        isMuted.wrappedValue.toggle()
        events.muteToggled(isMuted: isMuted.wrappedValue)
    }

    /// What the picture in picture button does: written to `events`, then `onPictureInPicture` runs.
    static func pictureInPicture(events: MediaControlsEvents, onPictureInPicture: () -> Void) {
        events.pictureInPictureTapped()
        onPictureInPicture()
    }

    // MARK: - Words

    /// "Playback position": VoiceOver's name for the scrubber.
    static var positionName: LocalizedStringResource {
        LocalizedStringResource(
            "Playback position",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the slider under a video or a piece of audio that shows, and moves, where it's \
                playing.
                """
        )
    }

    /// "Picture in Picture".
    static var pictureInPictureName: LocalizedStringResource {
        LocalizedStringResource(
            "Picture in Picture",
            bundle: #bundle,
            comment: """
                The name of the button that keeps a video playing in a small window over other apps, as the system \
                names the feature.
                """
        )
    }
}

/// How a player's position reads to VoiceOver: where it is, then the whole length, both in words, "12 seconds of 1
/// minute, 2 seconds", in the reader's locale. A format style, so the scrubber keeps its value in seconds and the
/// words resolve in whichever locale reads them.
struct PlaybackPositionFormat: FormatStyle {
    /// The length of what's playing.
    var duration: Duration
    /// The locale the words are written in.
    var locale: Locale

    /// The style for something `duration` long, in `locale`.
    init(duration: Duration, locale: Locale = .autoupdatingCurrent) {
        self.duration = duration
        self.locale = locale
    }

    /// "12 seconds of 1 minute, 2 seconds": `seconds`, never below zero, of the length, each as the kit reads a length.
    func format(_ seconds: Double) -> String {
        let style = DurationFormat.spokenStyle.locale(locale)
        let position = style.format(.seconds(max(seconds.isFinite ? seconds : 0, 0)))
        return KitWords.part(position, of: style.format(duration), in: locale)
    }

    /// The style, writing in `locale`.
    func locale(_ locale: Locale) -> PlaybackPositionFormat {
        PlaybackPositionFormat(duration: duration, locale: locale)
    }
}

/// What a player's controls write to the log, under "ui.media-controls": play, pause, try again, seeks, mute and
/// picture in picture that people ask for, each change of state, and playback that failed. Never what plays, where it
/// is exactly or how long it is.
struct MediaControlsEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-controls"

    /// Events written to `log`, under the controls' category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked to play.
    func playTapped() {
        log.info("playTapped")
    }

    /// A person asked to pause.
    func pauseTapped() {
        log.info("pauseTapped")
    }

    /// A person asked to try playing again after a failure.
    func retryTapped() {
        log.info("retryTapped")
    }

    /// A person moved the position, to one in `band`.
    func seeked(to band: DurationBand) {
        log.info("seeked to=\(name: band)")
    }

    /// A person turned the sound off, where `isMuted`, or on.
    func muteToggled(isMuted: Bool) {
        if isMuted {
            log.info("muteToggled to=on")
        } else {
            log.info("muteToggled to=off")
        }
    }

    /// A person asked for picture in picture.
    func pictureInPictureTapped() {
        log.info("pictureInPictureTapped")
    }

    /// The player's state changed to `state`.
    func stateChanged(_ state: PlaybackState) {
        log.debug("stateChanged state=\(name: state)")
    }

    /// What it plays couldn't be loaded or played.
    func playbackFailed() {
        log.warning("playbackFailed")
    }
}
