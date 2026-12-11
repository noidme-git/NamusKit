import NamusKitCore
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

    @Test("Voice Control answers to \"Voice message\", and to Play, or Pause while it plays")
    func voiceControl() {
        func names(_ state: PlaybackState) -> [String?] {
            VoiceClipPlayerLook.accessibility(duration: .seconds(42), position: .zero, state: state)
                .inputLabels.map(\.english)
        }
        #expect(names(.paused) == ["Voice message", "Play"])
        #expect(names(.playing) == ["Voice message", "Pause"])
    }

    @Test("A swipe or an arrow key moves 5 seconds, never past either end")
    func stepping() {
        #expect(VoiceClipPlayerLook.stepped(10, .increment, lastSecond: 42) == 15)
        #expect(VoiceClipPlayerLook.stepped(40, .increment, lastSecond: 42) == 42)
        #expect(VoiceClipPlayerLook.stepped(3, .decrement, lastSecond: 42) == 0)
    }

    @Test("The speed steps 1×, 1.5×, 2× and round again")
    func speeds() {
        #expect(VoiceClipPlayerLook.nextRate(after: 1) == 1.5)
        #expect(VoiceClipPlayerLook.nextRate(after: 1.5) == 2)
        #expect(VoiceClipPlayerLook.nextRate(after: 2) == 1)
        #expect(VoiceClipPlayerLook.nextRate(after: 1.25) == 1.5)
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
        VoiceClipPlayer.changeRate(rate.binding, events: events)
        #expect(rate.value == 2)
        #expect(plays.value == 2)
        #expect(sink.entries.map(\.message) == [
            "playTapped source=tap", "retryTapped source=accessibility", "seeked to=longer", "rateChanged rate=200"
        ])
    }

    @Test("A seek is written as a band, never the second")
    func bands() {
        #expect(DurationBand(seconds: 0) == .underTenSeconds)
        #expect(DurationBand(seconds: 10) == .underOneMinute)
        #expect(DurationBand(seconds: 60) == .underFiveMinutes)
        #expect(DurationBand(seconds: 300) == .longer)
    }

    @Test("A clip that fails to load writes a warning once, and its state changes at debug")
    func failure() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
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
            .log(log)
        }
        let stage = Stage(player(.loading))
        stage.show(player(.failed))
        stage.show(player(.failed))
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

    @Test("Its tokens change the theme's for it alone")
    func tokens() {
        #expect(VoiceClipPlayerTokens().resolvedAvatarSize == .medium)
        #expect(VoiceClipPlayerTokens(spacing: 4).overridden(by: VoiceClipPlayerTokens(avatarSize: .small))
            == VoiceClipPlayerTokens(avatarSize: .small, spacing: 4))
        let components = Theme.Components(voiceClipPlayer: VoiceClipPlayerTokens(avatarSize: .small))
        #expect(components.overriddenNames == ["voiceClipPlayer"])
    }
}
