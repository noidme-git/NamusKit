import NamusKitCore
import SwiftUI

/// A voice clip player's rules and what VoiceOver hears of it: pure value code, which writes nothing to the log.
enum VoiceClipPlayerLook {
    /// What an accessibility action asks of the player.
    enum Action: Hashable, Sendable {
        /// A double tap: play, or pause while playing.
        case togglePlayback
        /// A swipe up or down: the tokens' step on or back.
        case step(StepDirection)
        /// The named action: the next speed.
        case changeSpeed
    }

    /// `duration` in whole seconds, rounded down; never below zero.
    static func seconds(_ duration: Duration) -> Int {
        max(Int(duration.components.seconds), 0)
    }

    /// How much of the clip has played, from 0 to 1.
    static func progress(_ second: Int, of lastSecond: Int) -> Double {
        lastSecond > 0 ? Double(second) / Double(lastSecond) : 0
    }

    /// `second` moved `step` seconds in `direction`, within the clip.
    static func stepped(_ second: Int, _ direction: StepDirection, by step: Int, lastSecond: Int) -> Int {
        let next = direction == .increment ? second + step : second - step
        return min(max(next, 0), lastSecond)
    }

    /// The speed after `rate` among `rates`: the one after it, round to the first after the last; for a speed that
    /// isn't among them, the first above it, or the first.
    static func nextRate(after rate: Double, in rates: [Double]) -> Double {
        guard !rates.isEmpty else { return 1 }
        if let index = rates.firstIndex(where: { abs($0 - rate) < 0.01 }) {
            return rates[(index + 1) % rates.count]
        }
        return rates.first { $0 > rate } ?? rates[0]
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

    /// What VoiceOver hears of a clip of `duration` at `position` in `state`, played or not (`isPlayed`), still
    /// arriving or not (`isLive`): one adjustable element, "Voice message, 42 seconds", or "Live voice message, 8
    /// seconds", then its state as its value: "Not played", "12 seconds played", "In progress" while it loads, or
    /// "Couldn't play"; a double tap plays or pauses it, or tries again, and "Change speed" is an action. Voice Control
    /// answers to "Voice message" and to "Play" or "Pause".
    static func accessibility(
        duration: Duration,
        position: Duration,
        state: PlaybackState,
        isPlayed: Bool = true,
        isLive: Bool = false
    ) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(isLive ? liveLabel(duration: duration) : label(duration: duration))),
            value: value(position: position, state: state, isPlayed: isPlayed),
            activation: ViewAccessibility.ActionValue(Action.togglePlayback),
            actions: [ViewAccessibility.NamedAction(.kit(changeSpeed), runs: Action.changeSpeed)],
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.step(.increment),
                decrement: Action.step(.decrement)
            ),
            inputLabels: [.kit(voiceMessage), .kit(state == .playing ? pauseName : playName)]
        )
    }

    /// What VoiceOver hears of where the clip is: "In progress" while it loads, "Couldn't play" once it failed, "Not
    /// played" before a clip the person hasn't played has started, else how much has played.
    static func value(position: Duration, state: PlaybackState, isPlayed: Bool) -> ViewAccessibility.Words {
        switch state {
        case .loading: InProgressAnnouncement.value
        case .failed: .kit(couldNotPlay)
        case .idle where !isPlayed && position <= .zero: .kit(notPlayed)
        case .idle, .playing, .paused, .ended: .given(played(position))
        }
    }

    /// "Live voice message, 8 seconds": a clip still arriving, with what has arrived of it in words.
    static func liveLabel(duration: Duration) -> Text {
        Text(
            "Live voice message, \(duration, format: DurationFormat.spokenStyle)",
            bundle: #bundle,
            comment: """
                VoiceOver's name for a voice message's player while the message is still being recorded and arriving \
                as it's played, with the length that has arrived in words: Live voice message, 8 seconds.
                """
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
            comment: """
                What VoiceOver announces when a voice message can't be played, and its value for the player after.
                """
        )
    }

    /// "Not played".
    static var notPlayed: LocalizedStringResource {
        LocalizedStringResource(
            "Not played",
            bundle: #bundle,
            comment: "VoiceOver's value for a voice message's player before the person has played the message."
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
