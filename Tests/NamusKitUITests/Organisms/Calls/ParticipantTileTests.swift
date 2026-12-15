import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ParticipantTileTests {
    @Test("VoiceOver reads the name, then what the tile shows of them, as one element")
    func words() {
        let plain = AccessibilityWords(ParticipantTileLook.accessibility(
            name: "Asha",
            state: ParticipantTileLook.State(video: .on, isMuted: false, isSpeaking: false, isPinned: false)
        ))
        #expect(plain.label == "Asha")
        #expect(plain.value == nil, "a tile showing them talk needs no words more")
        let all = AccessibilityWords(ParticipantTileLook.accessibility(
            name: "Asha",
            state: ParticipantTileLook.State(video: .off, isMuted: true, isSpeaking: true, isPinned: true)
        ))
        #expect(all.label == "Asha")
        #expect(all.value == "Speaking, Microphone off, Video off, Pinned to the screen")
        let paused = AccessibilityWords(ParticipantTileLook.accessibility(
            name: "Asha",
            state: ParticipantTileLook.State(video: .paused, isMuted: false, isSpeaking: false, isPinned: false)
        ))
        #expect(paused.value == "Video paused")
        let element = ParticipantTileLook.accessibility(name: "Asha", state: ParticipantTileLook.State(video: .on))
        #expect(element.element == .ignoringParts)
        #expect(!element.traits.contains(.isButton), "the tile shows; the call screen around it acts")
    }

    @Test("The drawn tile applies the reading of what it shows")
    func applied() {
        let state = ParticipantTileLook.State(video: .off, isMuted: true, isSpeaking: false, isPinned: false)
        let applied = AppliedAccessibilityReading.values(in: ParticipantTile("Asha", video: .off, isMuted: true))
        #expect(applied.contains(ParticipantTileLook.accessibility(name: "Asha", state: state)))
    }

    /// A renderer that drew nothing, such as a video not started yet, left the tile empty: no name, no reading.
    @Test("A tile whose renderer draws nothing still shows the name and reads as the person")
    func emptyRenderer() throws {
        let tile = ParticipantTile("Asha", video: .on, isPinned: true)
        let state = ParticipantTileLook.State(video: .on, isPinned: true)
        #expect(AppliedAccessibilityReading.values(in: tile.frame(width: 160, height: 200))
            .contains(ParticipantTileLook.accessibility(name: "Asha", state: state)))
        try ComponentDirection.expectDraws(tile, width: 160, height: 200, family: .solid, direction: .leftToRight)
    }

    @Test("Its picture follows the video: the app's renderer when on or paused, the avatar when off")
    func picture() {
        #expect(ParticipantTileLook.showsRenderer(.on))
        #expect(ParticipantTileLook.showsRenderer(.paused))
        #expect(!ParticipantTileLook.showsRenderer(.off))
        #expect(ParticipantTileLook.showsPausedNotice(.paused))
        #expect(!ParticipantTileLook.showsPausedNotice(.on))
    }

    @Test("It only draws: whatever it shows, it writes nothing")
    func silent() {
        let log = ComponentLog()
        func tile(_ video: ParticipantVideo, isMuted: Bool, isSpeaking: Bool) -> some View {
            ParticipantTile("Asha", video: video, isMuted: isMuted, isSpeaking: isSpeaking, isPinned: true) {
                Color.clear
            }
            .log(log.log)
        }
        let stage = Stage(tile(.off, isMuted: false, isSpeaking: false))
        stage.show(tile(.paused, isMuted: true, isSpeaking: true))
        stage.show(tile(.on, isMuted: false, isSpeaking: true))
        #expect(log.written.isEmpty)
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for video in ParticipantVideo.allCases {
            try ComponentDirection.expectDraws(
                ParticipantTile("Asha Rao", video: video, isMuted: true, isSpeaking: true, isPinned: true) {
                    Color.clear
                },
                width: 180,
                height: 240,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "A name in each script shows inside the tile at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            ParticipantTile(sample.name, isMuted: true, isPinned: true),
            textSize: textSize,
            width: 180
        )
    }

    @Test("Its padding and avatar size come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ParticipantTileMetrics(ParticipantTileTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.avatarSize == .large)
        let custom = ParticipantTileMetrics(ParticipantTileTokens(padding: 6, avatarSize: .extraLarge), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.avatarSize == .extraLarge)
    }
}
