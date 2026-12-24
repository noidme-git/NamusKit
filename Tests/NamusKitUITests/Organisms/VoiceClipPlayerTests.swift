import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct VoiceClipPlayerTests {
    @Test("VoiceOver hears \"Voice message, 42 seconds\", then \"12 seconds played\", adjustable, with Change speed")
    func words() throws {
        let accessibility = VoiceClipPlayerLook.accessibility(
            duration: .seconds(42),
            position: .seconds(12),
            state: .paused
        )
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.spokenGivenLabel == "Voice message, 42 seconds")
        #expect(accessibility.value?.spokenEnglish == "12 seconds played")
        #expect(accessibility.activation?.value(as: VoiceClipPlayerLook.Action.self) == .togglePlayback)
        #expect(accessibility.actions.map(\.name.english) == ["Change speed"])
        let adjustment = try #require(accessibility.adjustment)
        #expect(adjustment.increment.value(as: VoiceClipPlayerLook.Action.self) == .step(.increment))
        #expect(adjustment.decrement.value(as: VoiceClipPlayerLook.Action.self) == .step(.decrement))
    }

    @Test("VoiceOver hears whether a clip is unplayed, loading, failed or still arriving, not only how much has played")
    func stateWords() {
        func reading(
            _ state: PlaybackState,
            position: Duration = .zero,
            isPlayed: Bool = true,
            isLive: Bool = false
        ) -> (label: String?, value: String?) {
            let accessibility = VoiceClipPlayerLook.accessibility(
                duration: .seconds(42),
                position: position,
                state: state,
                isPlayed: isPlayed,
                isLive: isLive
            )
            return (accessibility.spokenGivenLabel, accessibility.value?.spokenEnglish)
        }
        #expect(reading(.idle, isPlayed: false).value == "Not played")
        #expect(reading(.idle, isPlayed: true).value != "Not played")
        #expect(reading(.paused, position: .seconds(12), isPlayed: false).value == "12 seconds played")
        #expect(reading(.loading, isPlayed: false).value == "In progress")
        #expect(reading(.failed, position: .seconds(12)).value == "Couldn't play")
        #expect(reading(.playing, position: .seconds(3), isLive: true).label == "Live voice message, 42 seconds")
        #expect(reading(.playing, position: .seconds(3)).label == "Voice message, 42 seconds")
        // A failed clip's double tap tries again: it's still the player's activation.
        let failed = VoiceClipPlayerLook.accessibility(duration: .seconds(8), position: .zero, state: .failed)
        #expect(failed.activation?.value(as: VoiceClipPlayerLook.Action.self) == .togglePlayback)
    }

    @Test("Voice Control answers to \"Voice message\", and to Play, or Pause while it plays")
    func voiceControl() {
        func names(_ state: PlaybackState) -> [String?] {
            VoiceClipPlayerLook.accessibility(duration: .seconds(42), position: .zero, state: state)
                .inputLabels.map(\.english)
        }
        #expect(names(.paused) == ["Voice message", "Play"])
        #expect(names(.playing) == ["Voice message", "Pause"])
    }

    @Test("A swipe or an arrow key moves the tokens' step, 5 seconds by default, never past either end")
    func stepping() {
        let step = VoiceClipPlayerTokens().resolvedSkipSeconds
        #expect(step == 5)
        #expect(VoiceClipPlayerLook.stepped(10, .increment, by: step, lastSecond: 42) == 15)
        #expect(VoiceClipPlayerLook.stepped(40, .increment, by: step, lastSecond: 42) == 42)
        #expect(VoiceClipPlayerLook.stepped(3, .decrement, by: step, lastSecond: 42) == 0)
        #expect(VoiceClipPlayerTokens(skipInterval: .seconds(10)).resolvedSkipSeconds == 10)
        #expect(VoiceClipPlayerTokens(skipInterval: .zero).resolvedSkipSeconds == 1)
    }

    @Test("The speed steps 1×, 1.5×, 2× and round again by default, or through the tokens' speeds")
    func speeds() {
        let rates = VoiceClipPlayerTokens().resolvedRates
        #expect(rates == [1, 1.5, 2])
        #expect(VoiceClipPlayerLook.nextRate(after: 1, in: rates) == 1.5)
        #expect(VoiceClipPlayerLook.nextRate(after: 1.5, in: rates) == 2)
        #expect(VoiceClipPlayerLook.nextRate(after: 2, in: rates) == 1)
        #expect(VoiceClipPlayerLook.nextRate(after: 1.25, in: rates) == 1.5)
        let own = VoiceClipPlayerTokens(rates: [1, 0.75, 1.25, -1, .nan]).resolvedRates
        #expect(own == [1, 0.75, 1.25])
        #expect(VoiceClipPlayerLook.nextRate(after: 1, in: own) == 0.75)
        #expect(VoiceClipPlayerLook.nextRate(after: 1.25, in: own) == 1)
        #expect(VoiceClipPlayerTokens(rates: []).resolvedRates == [1, 1.5, 2])
    }

    @Test("The time shows the position once the clip has started, its length before and after")
    func shownTime() {
        let length = Duration.seconds(42)
        #expect(VoiceClipPlayerLook.shownTime(position: 12, duration: length, state: .playing) == .seconds(12))
        #expect(VoiceClipPlayerLook.shownTime(position: 12, duration: length, state: .paused) == .seconds(12))
        #expect(VoiceClipPlayerLook.shownTime(position: 0, duration: length, state: .idle) == length)
        #expect(VoiceClipPlayerLook.shownTime(position: 42, duration: length, state: .ended) == length)
    }

    @Test("The microphone is filled in the accent until played, an outline after: a shape as well as a colour")
    func microphone() {
        #expect(VoiceClipPlayerLook.microphone(isPlayed: false).systemImage == "mic.fill")
        #expect(VoiceClipPlayerLook.microphone(isPlayed: false).coloring == .accent)
        #expect(VoiceClipPlayerLook.microphone(isPlayed: true).systemImage == "mic")
        #expect(VoiceClipPlayerLook.microphone(isPlayed: true).coloring == .neutral)
    }

    @Test("Play writes how, try again after a failure, a seek its band, a speed its percentage: never the clip")
    func logs() {
        let sink = InMemoryLogSink()
        let events = VoiceClipPlayerEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let plays = HeldValue(0)
        VoiceClipPlayer.play(state: .idle, source: .tap, events: events) { plays.value += 1 }
        VoiceClipPlayer.play(state: .failed, source: .accessibility, events: events) { plays.value += 1 }
        let position = HeldValue(Duration.zero)
        VoiceClipPlayer.seek(position.binding, to: 400, events: events)
        #expect(position.value == .seconds(400))
        let rate = HeldValue(1.5)
        VoiceClipPlayer.changeRate(rate.binding, among: [1, 1.5, 2], events: events)
        #expect(rate.value == 2)
        #expect(plays.value == 2)
        #expect(sink.entries.map(\.message) == [
            "playTapped source=tap", "retryTapped source=accessibility", "seeked to=longer", "rateChanged rate=200"
        ])
    }

    @Test("A clip that fails to load says so once, through the announcer, and writes a warning once; state at debug")
    func failure() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let heard = HeardAnnouncements()
        func player(_ state: PlaybackState) -> some View {
            VoiceClipPlayer(
                levels: [0.3, 0.9],
                duration: .seconds(8),
                state: state,
                position: .constant(.zero),
                rate: .constant(1),
                isPlayed: false,
                onPlay: {},
                onPause: {}
            )
            .environment(\.announcer, Announcer { heard.announce($0) })
            .log(log)
        }
        let stage = Stage(player(.loading))
        stage.show(player(.failed))
        stage.show(player(.failed))
        #expect(heard.words == ["Couldn't play"])
        let own = sink.entries.filter { $0.category == VoiceClipPlayerEvents.category }
        #expect(own.map(\.message) == ["stateChanged state=failed", "loadFailed"])
        #expect(own.map(\.level) == [.debug, .warning])
    }

    @Test("The waveform takes touches over the minimum area, and the player is one adjustable element")
    func targets() {
        let player = VoiceClipPlayer(
            levels: [0.3, 0.9],
            duration: .seconds(8),
            state: .paused,
            position: .constant(.seconds(2)),
            rate: .constant(1),
            isPlayed: true,
            onPlay: {},
            onPause: {}
        )
        let applied = AppliedAccessibilityReading.values(in: player)
        #expect(applied.contains(PositionInputLook.target))
        #expect(applied.contains { $0.adjustment != nil && $0.element == .ignoringParts })
    }

    /// The player played its haptic on every change of the speed, so a speed the app brought back as the clip loaded
    /// buzzed with no touch.
    @Test("A speed the person chooses plays the haptic, as VoiceOver's Change speed does; one the app sets, none")
    func speedHapticFollowsThePerson() async throws {
        let rate = HeldValue(1.0)
        func player() -> some View {
            VoiceClipPlayer(
                levels: [0.3, 0.9],
                duration: .seconds(8),
                state: .paused,
                position: .constant(.zero),
                rate: rate.binding,
                isPlayed: true,
                onPlay: {},
                onPause: {}
            )
        }
        let drawn = DrawnAccessibility(player())
        #expect(drawn.appliedHaptics == [.selection])
        rate.value = 1.5
        drawn.show(player())
        #expect(drawn.playedHaptics.isEmpty, "the app set the speed: nothing a person did")
        try drawn.performAction(named: "Change speed")
        await settle()
        drawn.draw()
        #expect(rate.value == 2)
        #expect(drawn.playedHaptics == [.selection], "the person's own change")
    }

    @Test("Its tokens change the theme's for it alone")
    func tokens() {
        #expect(VoiceClipPlayerTokens().resolvedAvatarSize == .medium)
        #expect(VoiceClipPlayerTokens(spacing: 4).overridden(by: VoiceClipPlayerTokens(avatarSize: .small))
            == VoiceClipPlayerTokens(avatarSize: .small, spacing: 4))
        let components = Theme.Components(voiceClipPlayer: VoiceClipPlayerTokens(avatarSize: .small))
        #expect(components.overriddenNames == ["voiceClipPlayer"])
    }
}
