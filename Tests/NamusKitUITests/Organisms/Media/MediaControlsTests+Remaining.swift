import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The time after a player's scrubber: the whole length, or the time still to play, in whole seconds either way.
extension MediaControlsTests {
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

    @Test(
        "With fractions of a second, the time still to play is the length's whole seconds less the time played's",
        arguments: [
            // 62.7 seconds shows 1:02, so at the start -1:02, never -1:03.
            (Duration.zero, Duration.milliseconds(62_700), Duration.seconds(62)),
            // 12.4 played of 62 shows 0:12, so -0:50, which adds up to 1:02.
            (.milliseconds(12_400), .seconds(62), .seconds(50)),
            (.milliseconds(12_400), .milliseconds(62_700), .seconds(50)),
            // 61.9 played shows 1:01 of 1:02, so -0:01; a player a little past the length it gave leaves nothing.
            (.milliseconds(61_900), .milliseconds(62_100), .seconds(1)),
            (.milliseconds(62_400), .milliseconds(62_100), .zero)
        ]
    )
    func trailingTimeInWholeSeconds(shown: Duration, duration: Duration, remaining: Duration) {
        let trailing = MediaControlsLook.trailingTime(shown: shown, duration: duration, showsTimeRemaining: true)
        #expect(trailing == .remaining(remaining))
    }

    @Test("The time still to play reads with the reader's minus sign and digits, in whole seconds as a length shows")
    func remainingFormat() {
        let english = DurationFormat.RemainingStyle(locale: Locale(identifier: "en_IN"))
        #expect(english.format(.seconds(50)) == "-0:50")
        #expect(english.format(.milliseconds(50_900)) == "-0:50")
        #expect(english.format(.seconds(3_661)) == "-1:01:01")
        #expect(english.format(.seconds(-3)) == "-0:00")
        #expect(english.locale(Locale(identifier: "hi_IN@numbers=deva")).format(.seconds(50)) == "-०:५०")
    }

    /// `controls` drawn 320 points wide, a pixel to the point, in the solid theme's light appearance.
    static func pixels(_ controls: MediaControls) throws -> Pixels {
        let drawn = controls
            .frame(width: 320)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        return try #require(OffscreenDrawing.image(of: drawn, scale: 1).flatMap { Pixels($0) })
    }

    /// Whether `one` and `other` are the same size and every pixel matches.
    static func same(_ one: Pixels, _ other: Pixels) -> Bool {
        guard one.width == other.width, one.height == other.height else { return false }
        for row in 0..<one.height {
            for column in 0..<one.width {
                let mine = one.colour(column: column, row: row)
                let theirs = other.colour(column: column, row: row)
                if mine.alpha != theirs.alpha || (mine.alpha > 0 && mine.colour != theirs.colour) {
                    return false
                }
            }
        }
        return true
    }

    @Test("Asked for the time still to play, the controls draw it for the length, in the length's whole seconds")
    func remainingDrawn() throws {
        func controls(duration: Duration, showsTimeRemaining: Bool) -> MediaControls {
            MediaControls(
                state: .paused,
                position: .constant(.seconds(12)),
                duration: duration,
                showsTimeRemaining: showsTimeRemaining
            ) {} onPause: {}
        }
        let remaining = try Self.pixels(controls(duration: Self.duration, showsTimeRemaining: true))
        let length = try Self.pixels(controls(duration: Self.duration, showsTimeRemaining: false))
        #expect(!Self.same(remaining, length), "-0:50 in place of 1:02")
        // 62.7 seconds shows 1:02 as 62 does, the scrubber's bounds are the same whole seconds, so at 12 seconds both
        // draw -0:50: a time still to play rounded up would draw -0:51 for the longer one.
        let longer = try Self.pixels(controls(duration: .milliseconds(62_700), showsTimeRemaining: true))
        #expect(Self.same(remaining, longer))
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
}
