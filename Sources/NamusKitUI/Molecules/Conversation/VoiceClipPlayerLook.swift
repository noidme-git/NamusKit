import NamusKitCore
import SwiftUI

/// A length of time as the log writes it: a band, never the exact length.
enum DurationBand: String, CaseIterable {
    /// Less than 10 seconds.
    case underTenSeconds
    /// From 10 seconds to less than a minute.
    case underOneMinute
    /// From a minute to less than 5 minutes.
    case underFiveMinutes
    /// 5 minutes or more.
    case longer

    /// The band `seconds` falls in.
    init(seconds: Int) {
        switch seconds {
        case ..<10: self = .underTenSeconds
        case ..<60: self = .underOneMinute
        case ..<300: self = .underFiveMinutes
        default: self = .longer
        }
    }
}

/// A voice clip player's rules and what VoiceOver hears of it: pure value code, which writes nothing to the log.
enum VoiceClipPlayerLook {
    /// What an accessibility action asks of the player.
    enum Action: Hashable, Sendable {
        /// A double tap: play, or pause while playing.
        case togglePlayback
        /// A swipe up or down: 5 seconds on or back.
        case step(StepDirection)
        /// The named action: the next speed.
        case changeSpeed
    }

    /// The speeds the chip steps through.
    static let rates: [Double] = [1, 1.5, 2]
    /// How far a swipe or an arrow key moves the position, in seconds.
    static let stepSeconds = 5

    /// `duration` in whole seconds, rounded down; never below zero.
    static func seconds(_ duration: Duration) -> Int {
        max(Int(duration.components.seconds), 0)
    }

    /// How much of the clip has played, from 0 to 1.
    static func progress(_ second: Int, of lastSecond: Int) -> Double {
        lastSecond > 0 ? Double(second) / Double(lastSecond) : 0
    }

    /// `second` moved 5 seconds in `direction`, within the clip.
    static func stepped(_ second: Int, _ direction: StepDirection, lastSecond: Int) -> Int {
        let next = direction == .increment ? second + stepSeconds : second - stepSeconds
        return min(max(next, 0), lastSecond)
    }

    /// The speed after `rate`: the next of ``rates``, or the first after the last.
    static func nextRate(after rate: Double) -> Double {
        rates.first { $0 > rate + 0.01 } ?? rates[0]
    }

    /// The time shown: the position once the clip has started, its length before and after it ends.
    static func shownTime(position second: Int, duration: Duration, state: PlaybackState) -> Duration {
        switch state {
        case .playing, .paused: .seconds(second)
        case .idle, .loading, .ended, .failed: second > 0 && state == .loading ? .seconds(second) : duration
        }
    }

    /// The microphone's symbol and colour: filled in the accent until the clip is played, an outline after.
    static func microphone(isPlayed: Bool) -> (systemImage: String, coloring: Icon.Coloring) {
        isPlayed ? ("mic", .neutral) : ("mic.fill", .accent)
    }

    /// What VoiceOver hears of a clip of `duration` at `position` in `state`: one adjustable element, "Voice message,
    /// 42 seconds", then "12 seconds played"; a double tap plays or pauses it, and "Change speed" is an action. Voice
    /// Control answers to "Voice message" and to "Play" or "Pause".
    static func accessibility(duration: Duration, position: Duration, state: PlaybackState) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(label(duration: duration))),
            value: .given(played(position)),
            activation: ViewAccessibility.ActionValue(Action.togglePlayback),
            actions: [ViewAccessibility.NamedAction(.kit(changeSpeed), runs: Action.changeSpeed)],
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.step(.increment),
                decrement: Action.step(.decrement)
            ),
            inputLabels: [.kit(voiceMessage), .kit(state == .playing ? pauseName : playName)]
        )
    }

    /// "Voice message, 42 seconds".
    static func label(duration: Duration) -> Text {
        Text(
            "Voice message, \(duration, format: DurationFormat.spokenStyle)",
            bundle: #bundle,
            comment: """
                VoiceOver's name for a voice message's player, with its length in words: Voice message, 42 seconds.
                """
        )
    }

    /// "12 seconds played".
    static func played(_ position: Duration) -> Text {
        Text(
            "\(position, format: DurationFormat.spokenStyle) played",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a voice message's player: how much has played, in words, such as 12 seconds \
                played.
                """
        )
    }

    /// "1.5×": the speed as the chip shows it.
    static func rateText(_ rate: Double) -> Text {
        Text(
            "\(rate, format: .number.precision(.fractionLength(0...1)))×",
            bundle: #bundle,
            comment: "A voice message's playback speed on its chip, such as 1.5×: the number, then the sign for times."
        )
    }

    /// "Voice message": what Voice Control answers to.
    static var voiceMessage: LocalizedStringResource {
        LocalizedStringResource(
            "Voice message",
            bundle: #bundle,
            comment: "A name Voice Control answers to for a voice message's player."
        )
    }

    /// "Play".
    static var playName: LocalizedStringResource {
        LocalizedStringResource("Play", bundle: #bundle, comment: "The name of the button that plays a voice message.")
    }

    /// "Pause".
    static var pauseName: LocalizedStringResource {
        LocalizedStringResource(
            "Pause",
            bundle: #bundle,
            comment: "The name of the button that pauses a voice message while it plays."
        )
    }

    /// "Try again".
    static var tryAgain: LocalizedStringResource {
        LocalizedStringResource(
            "Try again",
            bundle: #bundle,
            comment: "The name of the button that tries again to play a voice message, or to send or download a file."
        )
    }

    /// "Change speed".
    static var changeSpeed: LocalizedStringResource {
        LocalizedStringResource(
            "Change speed",
            bundle: #bundle,
            comment: "VoiceOver's action on a voice message's player that steps its playback speed: 1×, 1.5×, 2×."
        )
    }

    /// "Live".
    static var live: LocalizedStringResource {
        LocalizedStringResource(
            "voice-clip.live",
            defaultValue: "Live",
            bundle: #bundle,
            comment: "A badge on a voice message that is still being recorded and arriving as it's played."
        )
    }

    /// "Couldn't play".
    static var couldNotPlay: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't play",
            bundle: #bundle,
            comment: "What VoiceOver announces when a voice message can't be played."
        )
    }
}

/// What a voice clip player writes to the log, under "ui.voice-clip-player": play, pause, try again, seeks and speed
/// changes people make, each change of state, and a clip that failed. Never the clip, its exact length or its speaker.
struct VoiceClipPlayerEvents {
    /// How a person asked.
    enum Source: String, CaseIterable {
        /// A tap on the player's button.
        case tap
        /// VoiceOver's double tap.
        case accessibility
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.voice-clip-player"

    /// Events written to `log`, under the voice clip player's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked to play.
    func playTapped(source: Source) {
        log.info("playTapped source=\(name: source)")
    }

    /// A person asked to pause.
    func pauseTapped(source: Source) {
        log.info("pauseTapped source=\(name: source)")
    }

    /// A person asked to try a failed clip again.
    func retryTapped(source: Source) {
        log.info("retryTapped source=\(name: source)")
    }

    /// A person moved through the clip, to a position in `band`.
    func seeked(to band: DurationBand) {
        log.info("seeked to=\(name: band)")
    }

    /// A person changed the speed to `rate`, written as a percentage: 150 for 1.5×.
    func rateChanged(to rate: Double) {
        log.info("rateChanged rate=\(Int((rate * 100).rounded()))")
    }

    /// The player's state changed to `state`.
    func stateChanged(_ state: PlaybackState) {
        log.debug("stateChanged state=\(name: state)")
    }

    /// The clip couldn't be loaded or played.
    func loadFailed() {
        log.warning("loadFailed")
    }
}
