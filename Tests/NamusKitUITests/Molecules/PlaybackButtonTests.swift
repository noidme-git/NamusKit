import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The button that plays and pauses: one control through the toggle, so focus stays on it.
@MainActor
struct PlaybackButtonTests {
    /// How many times `name` appears in the type `view`'s body draws.
    static func count(of name: String, in view: some View) -> Int {
        String(reflecting: type(of: view.body)).components(separatedBy: name).count - 1
    }

    /// An if/else built a Pause button and a Play button, so each press replaced the control under VoiceOver's, the
    /// keyboard's or Switch Control's focus, and the person lost their place.
    @Test("Play and Pause are one button, so it keeps its identity and focus as a press toggles it")
    func playPauseKeepsIdentity() {
        let button = PlayPauseButton(isPlaying: true, backdrop: .content, play: {}, pause: {})
        #expect(Self.count(of: "IconButton", in: button) == 1)
        #expect(Self.count(of: "_ConditionalContent", in: button) == 0, "no choice between two buttons")
    }

    @Test("A player's button is one play and pause button through idle, playing, paused and ended")
    func playbackKeepsOneButton() {
        let button = PlaybackButton(state: .playing, backdrop: .media, play: {}, pause: {})
        #expect(Self.count(of: "PlayPauseButton", in: button) == 1)
    }

    @Test("It's named and drawn Pause while it plays, and Play otherwise")
    func face() {
        #expect(PlaybackButtonLook.title(isPlaying: true).key == KitWords.pause.key)
        #expect(PlaybackButtonLook.title(isPlaying: false).key == KitWords.play.key)
        #expect(PlaybackButtonLook.systemImage(isPlaying: true) == "pause.fill")
        #expect(PlaybackButtonLook.systemImage(isPlaying: false) == "play.fill")
    }

    @Test("Activated, it pauses while it plays and plays otherwise, as a tap does")
    func activation() throws {
        var asked: [String] = []
        for isPlaying in [true, false] {
            let name = String(localized: PlaybackButtonLook.title(isPlaying: isPlaying))
            let drawn = DrawnAccessibility(
                PlayPauseButton(
                    isPlaying: isPlaying,
                    backdrop: .content,
                    play: { asked.append("play") },
                    pause: { asked.append("pause") }
                )
            )
            try drawn.activate { $0.label.words?.spokenEnglish == name }
        }
        #expect(asked == ["pause", "play"])
    }
}
