import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaControlsTests {
    static let duration = Duration.seconds(62)

    /// Controls in `state` at 12 seconds of ``duration``, muted or not where `isMuted` is given, with picture in
    /// picture where `onPictureInPicture` is.
    static func controls(
        _ state: PlaybackState,
        position: Binding<Duration> = .constant(.seconds(12)),
        isMuted: Binding<Bool>? = .constant(false),
        onPictureInPicture: (() -> Void)? = {}
    ) -> MediaControls {
        MediaControls(
            state: state,
            position: position,
            duration: duration,
            isMuted: isMuted,
            onPlay: {},
            onPause: {},
            onPictureInPicture: onPictureInPicture
        )
    }

    /// The English labels of what `view` gives VoiceOver as drawn.
    static func labels(in view: some View) -> [String] {
        AppliedAccessibilityReading.values(in: view.frame(width: 320)).compactMap { AccessibilityWords($0).label }
    }

    @Test("VoiceOver reads the scrubber as \"Playback position\", adjustable, at \"12 seconds of 1 minute, 2 seconds\"")
    func positionWords() throws {
        let reading = MediaControlsLook.positionAccessibility(position: .seconds(12), duration: Self.duration)
        let words = AccessibilityWords(reading)
        #expect(words.label == "Playback position")
        #expect(words.value == "12 seconds of 1 minute, 2 seconds")
        #expect(reading.adjustment != nil)
        #expect(reading.element == .ignoringParts)
        let format = PlaybackPositionFormat(duration: Self.duration).locale(Locale(identifier: "en_IN"))
        #expect(format.format(0) == "0 seconds of 1 minute, 2 seconds")
        #expect(format.format(62) == "1 minute, 2 seconds of 1 minute, 2 seconds")
        let applied = AppliedAccessibilityReading.values(in: Self.controls(.paused).frame(width: 320))
        #expect(applied.contains(reading))
    }

    @Test(
        "The button follows the state: Play, Pause while it plays, a ring while it loads, Try Again once it failed",
        arguments: [
            (PlaybackState.idle, "Play"), (.paused, "Play"), (.ended, "Play"), (.playing, "Pause"),
            (.failed, "Try Again")
        ]
    )
    func button(state: PlaybackState, name: String) {
        let labels = Self.labels(in: Self.controls(state))
        #expect(labels.contains(name))
        let others = Set(["Play", "Pause", "Try Again"]).subtracting([name])
        #expect(others.isDisjoint(with: labels))
    }

    @Test("While it loads the button is the kit's ring, never Play or Pause")
    func loading() {
        let labels = Self.labels(in: Self.controls(.loading))
        #expect(labels.allSatisfy { !["Play", "Pause", "Try Again"].contains($0) })
    }

    @Test("Play, pause and try again write what a person asked for, never what plays")
    func playback() {
        let log = ComponentLog()
        let events = MediaControlsEvents(log: log.log)
        var plays = 0
        var pauses = 0
        MediaControlsLook.play(state: .paused, events: events) { plays += 1 }
        MediaControlsLook.play(state: .failed, events: events) { plays += 1 }
        MediaControlsLook.pause(events: events) { pauses += 1 }
        #expect(plays == 2)
        #expect(pauses == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "playTapped"),
            LogCoverageTests.Written(.info, "retryTapped"),
            LogCoverageTests.Written(.info, "pauseTapped")
        ])
    }

    @Test("A scrub seeks once, where it settled, with the band it went to; one that ends where it began doesn't seek")
    func seeking() {
        let log = ComponentLog()
        let events = MediaControlsEvents(log: log.log)
        let position = HeldValue(Duration.seconds(12))
        MediaControlsLook.seek(position.binding, to: 40, events: events)
        #expect(position.value == .seconds(40))
        MediaControlsLook.seek(position.binding, to: 40, events: events)
        // A tap on the thumb settles where the position already is, rounded as the scrubber rounds it.
        position.value = .milliseconds(40_300)
        MediaControlsLook.seek(position.binding, to: 40, events: events)
        #expect(position.value == .milliseconds(40_300))
        #expect(log.written == [LogCoverageTests.Written(.info, "seeked to=underOneMinute")])
    }

    @Test("A swipe up on the scrubber seeks the tokens' step on, once")
    func swipeSeeks() throws {
        let log = ComponentLog()
        let position = HeldValue(Duration.seconds(12))
        try DrawnAccessibility(
            Self.controls(.playing, position: position.binding)
                .frame(width: 320)
                .log(log.log)
        )
        .adjust(.increment, where: { $0.element == .ignoringParts })
        #expect(position.value == .seconds(17))
        let own = log.sink.entries.filter { $0.category == MediaControlsEvents.category }
        #expect(own.map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.info, "seeked to=underOneMinute")])
    }

    @Test("The scrubber's bounds are the whole length, in whole seconds; with no length, or once failed, it can't move")
    func bounds() {
        #expect(MediaControlsLook.bounds(duration: Self.duration) == 0...62)
        #expect(MediaControlsLook.bounds(duration: .milliseconds(62_900)) == 0...62)
        #expect(MediaControlsLook.bounds(duration: .seconds(-3)) == 0...0)
        #expect(MediaControlsLook.seconds(.milliseconds(12_500)) == 12.5)
        #expect(MediaControlsLook.isSeekable(state: .playing, duration: Self.duration))
        #expect(MediaControlsLook.isSeekable(state: .loading, duration: Self.duration))
        #expect(!MediaControlsLook.isSeekable(state: .failed, duration: Self.duration))
        #expect(!MediaControlsLook.isSeekable(state: .paused, duration: .zero))
    }

    @Test("The time after the scrubber is the whole length, or where the app asks, the time still to play")
    func trailingTime() {
        #expect(MediaControlsLook.trailingTime(shown: .seconds(12), duration: Self.duration, showsTimeRemaining: false)
            == .length(Self.duration))
        #expect(MediaControlsLook.trailingTime(shown: .seconds(12), duration: Self.duration, showsTimeRemaining: true)
            == .remaining(.seconds(50)))
        // A player a little past the length it gave leaves nothing to play, never a time below zero.
        #expect(MediaControlsLook.trailingTime(shown: .seconds(64), duration: Self.duration, showsTimeRemaining: true)
            == .remaining(.zero))
    }

    @Test("The time still to play reads with the reader's minus sign and digits, rounded up to add up to the length")
    func remainingFormat() {
        let english = DurationFormat.RemainingStyle(locale: Locale(identifier: "en_IN"))
        // 12.4 seconds played of 62 shows 0:12 and 0:50, never 0:49.
        #expect(english.format(.milliseconds(49_600)) == "-0:50")
        #expect(english.format(.seconds(50)) == "-0:50")
        #expect(english.format(.seconds(3_661)) == "-1:01:01")
        #expect(english.format(.seconds(-3)) == "-0:00")
        #expect(english.locale(Locale(identifier: "hi_IN@numbers=deva")).format(.seconds(50)) == "-०:५०")
    }

    @Test(
        "Showing the time still to play, it stays inside a narrow phone, at both sizes",
        arguments: ScriptRenderingTests.textSizes
    )
    func remainingDraws(textSize: DynamicTypeSize) throws {
        let controls = MediaControls(
            state: .playing,
            position: .constant(.seconds(12)),
            duration: Self.duration,
            showsTimeRemaining: true
        ) {} onPause: {}
        try ComponentScripts.expectInside(controls, textSize: textSize, width: ComponentScripts.narrowWidth)
    }

    @Test("Mute's name and symbol follow the sound, and each change writes whether it's on or off")
    func mute() {
        #expect(String(localized: MediaControlsLook.muteName(isMuted: false)) == "Mute")
        #expect(String(localized: MediaControlsLook.muteName(isMuted: true)) == "Unmute")
        #expect(MediaControlsLook.muteSymbol(isMuted: false) == "speaker.wave.2.fill")
        #expect(MediaControlsLook.muteSymbol(isMuted: true) == "speaker.slash.fill")
        let log = ComponentLog()
        let isMuted = HeldValue(false)
        MediaControlsLook.toggleMute(isMuted.binding, events: MediaControlsEvents(log: log.log))
        #expect(isMuted.value)
        MediaControlsLook.toggleMute(isMuted.binding, events: MediaControlsEvents(log: log.log))
        #expect(!isMuted.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "muteToggled to=on"),
            LogCoverageTests.Written(.info, "muteToggled to=off")
        ])
        #expect(Self.labels(in: Self.controls(.paused, isMuted: .constant(true))).contains("Unmute"))
        let silent = Self.labels(in: Self.controls(.paused, isMuted: nil))
        #expect(!silent.contains("Mute") && !silent.contains("Unmute"))
    }

    @Test("Picture in Picture shows only where the app offers it, and writes its tap")
    func pictureInPicture() {
        #expect(Self.labels(in: Self.controls(.playing)).contains("Picture in Picture"))
        #expect(!Self.labels(in: Self.controls(.playing, onPictureInPicture: nil)).contains("Picture in Picture"))
        let log = ComponentLog()
        var taps = 0
        MediaControlsLook.pictureInPicture(events: MediaControlsEvents(log: log.log)) { taps += 1 }
        #expect(taps == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "pictureInPictureTapped")])
    }

    @Test("Once it can't play it says so once, and writes a warning; each change of state is written at debug")
    func failure() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func drawn(_ state: PlaybackState) -> some View {
            Self.controls(state)
                .frame(width: 320)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .log(log.log)
        }
        let stage = Stage(drawn(.loading))
        stage.show(drawn(.failed))
        stage.show(drawn(.failed))
        #expect(heard.words == ["Couldn't play"])
        let own = log.sink.entries.filter { $0.category == MediaControlsEvents.category }
        #expect(own.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.debug, "stateChanged state=failed"),
            LogCoverageTests.Written(.warning, "playbackFailed")
        ])
    }

    @Test(
        "It draws inside its frame in every theme and direction: playing, loading and failed",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        for state in [PlaybackState.playing, .loading, .failed] {
            // Inset from the video's edges, as an app lays them: the buttons float, and a raised theme's shadows reach
            // past them.
            try ComponentDirection.expectDraws(
                Self.controls(state).padding(32),
                width: 360,
                height: 160,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "At the largest text sizes it stacks, and stays inside a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Self.controls(.paused),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing and step come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(MediaControlsTokens().spacing(in: theme) == theme.spacing.small)
        #expect(MediaControlsTokens(spacing: 6).spacing(in: theme)
            == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(MediaControlsTokens().resolvedSkipSeconds == 5)
        #expect(MediaControlsTokens(skipInterval: .seconds(10)).resolvedSkipSeconds == 10)
        #expect(MediaControlsTokens(skipInterval: .zero).resolvedSkipSeconds == 1)
        #expect(MediaControlsTokens(spacing: 4).overridden(by: MediaControlsTokens(skipInterval: .seconds(15)))
            == MediaControlsTokens(spacing: 4, skipInterval: .seconds(15)))
        let components = Theme.Components(mediaControls: MediaControlsTokens(spacing: 4))
        #expect(components.overriddenNames == ["mediaControls"])
    }
}
