import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ParticipantTileTests {
    /// `tile` drawn 180 by 240 points, a pixel to the point, in the solid theme's light appearance.
    static func pixels(_ tile: some View) throws -> Pixels {
        let drawn = tile
            .frame(width: 180, height: 240)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        return try #require(OffscreenDrawing.image(of: drawn, scale: 1).flatMap(Pixels.init))
    }

    /// The pixels of `tile` at least half covered, each as its row times the width plus its column.
    static func covered(_ tile: some View) throws -> Set<Int> {
        let pixels = try Self.pixels(tile)
        var covered = Set<Int>()
        for row in 0..<pixels.height {
            for column in 0..<pixels.width where pixels.colour(column: column, row: row).alpha >= 128 {
                covered.insert(row * pixels.width + column)
            }
        }
        return covered
    }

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

    /// The avatar's card surface had the card's large corners inside a clip and an outline with the medium ones, so
    /// the background showed in a tile's corners while its video was off, and the outline missed the picture.
    @Test("A tile keeps one shape, the card's: its video, its avatar's surface and its outline fill the same corners")
    func oneShape() throws {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(ParticipantTileLook.shape(in: theme) == theme.corners.shape(for: .card))
        let avatar = try Self.covered(ParticipantTile("Asha", video: .off))
        let video = try Self.covered(ParticipantTile("Asha", video: .on) { Color.green })
        let speaking = try Self.covered(ParticipantTile("Asha", video: .off, isSpeaking: true))
        // Where two edges fall on a pixel's middle, rounding may cover it in one drawing and not the other.
        #expect(avatar.symmetricDifference(video).count <= 8, "the video is cut to the avatar's corners")
        #expect(avatar.symmetricDifference(speaking).count <= 8, "the outline follows the avatar's corners")
    }

    /// The name was once drawn in the theme's caption text, dark in the light appearance, on the dark scrim.
    @Test("In the light appearance the name reads light over the scrim along the tile's bottom")
    func nameOverScrim() throws {
        // A name of a space lays the caption out as tall as a name does, and draws no letters.
        let named = try Self.pixels(ParticipantTile("Asha Rao", video: .off))
        let unnamed = try Self.pixels(ParticipantTile(" ", video: .off))
        func luminance(_ colour: SRGBColor) -> Int {
            (299 * Int(colour.red) + 587 * Int(colour.green) + 114 * Int(colour.blue)) / 1000
        }
        var lighter = 0
        var darker = 0
        // The caption's rows, below the avatar in the middle.
        for row in 200..<named.height {
            for column in 0..<named.width {
                let letter = luminance(named.colour(column: column, row: row).colour)
                let scrim = luminance(unnamed.colour(column: column, row: row).colour)
                if letter - scrim > 40 { lighter += 1 }
                if scrim - letter > 40 { darker += 1 }
            }
        }
        #expect(lighter > 20, "the name draws in a light colour")
        #expect(darker == 0, "no part of the name is darker than the scrim under it")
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
        // Paused, muted and pinned at once: the note over the picture, and the name between the marks.
        try ComponentScripts.expectInside(
            ParticipantTile(sample.name, video: .paused, isMuted: true, isPinned: true) { Color.gray }
                .frame(height: 240),
            textSize: textSize,
            width: 180,
            "paused"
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
