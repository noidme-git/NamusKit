import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The states the kit shows by colour, drawn with Differentiate Without Color on and off.
extension ComponentRenderingTests {
    /// A state the kit shows by colour, drawn as a sample, and the colour its mark is drawn in.
    enum ColourState: String, CaseIterable, CustomTestStringConvertible {
        case tonedChip
        case countdownEndingSoon
        case invalidField
        case readMark

        var testDescription: String {
            rawValue
        }

        /// Monday, 30 November 2026, 00:53 UTC: the moment the countdown is drawn at, so it never reads the clock.
        private static let moment = Date(timeIntervalSince1970: 1_796_000_000)

        /// The colour the state's extra mark is drawn in, in the solid family's light palette.
        var markColour: SRGBColor {
            let palette = Theme.solid.palette(for: .light)
            return switch self {
            case .tonedChip: palette.success.text
            case .countdownEndingSoon: palette.warning.text
            case .invalidField: palette.danger.text
            case .readMark: palette.accent.text
            }
        }

        /// The state's sample.
        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .tonedChip:
                Chip(Text(verbatim: "Hiking"), tone: .success)
            case .countdownEndingSoon:
                CountdownFace(
                    now: Self.moment,
                    end: Self.moment.addingTimeInterval(30 * 60),
                    warning: 60 * 60,
                    endedText: Text(verbatim: "Ended")
                )
            case .invalidField:
                TextField(text: .constant("ada@")) { Text(verbatim: "Email") }
                    .fieldSurface(isInvalid: true)
                    .frame(width: 240)
            case .readMark:
                DeliveryMark(.read)
            }
        }
    }

    /// The last hour of a countdown, a reaction a person gave and an invalid field against a focused one differed only
    /// in colour; a read message's mark is delivered's in the accent, and with the setting it's drawn heavier.
    @Test(
        "With Differentiate Without Color, a state shown by colour draws a mark it doesn't draw without it",
        arguments: ColourState.allCases
    )
    func differentiatesWithoutColor(state: ColourState) throws {
        func markPixels(differentiatesWithoutColor: Bool) throws -> Int {
            let view = state.view
                .padding(8)
                .theme(.solid)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            return pixels.count(of: state.markColour, inColumns: 0..<pixels.width)
        }
        #expect(try markPixels(differentiatesWithoutColor: true) > markPixels(differentiatesWithoutColor: false))
    }

    /// A toned caption label's tone is never the only sign of what it means: it draws its icon and words in the tone
    /// with the setting on or off, and they say what the tone does.
    @Test("A toned caption label draws its icon and words in its tone, the same with Differentiate Without Color")
    func tonedCaptionLabel() throws {
        let tone = Theme.solid.palette(for: .light).success.text
        func tonePixels(differentiatesWithoutColor: Bool) throws -> Int {
            let view = Label(String("Verified purchase"), systemImage: "checkmark.seal")
                .labelStyle(.caption(tone: .success))
                .padding(8)
                .theme(.solid)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            return pixels.count(of: tone, inColumns: 0..<pixels.width)
        }
        let plain = try tonePixels(differentiatesWithoutColor: false)
        #expect(plain > 0)
        #expect(try tonePixels(differentiatesWithoutColor: true) == plain)
    }

    /// How much of a clip has played showed as the accent against the colour for marks: with the setting on, the bars
    /// not yet played are outlines, so they draw less of their colour, and the played ones draw the same.
    @Test("With Differentiate Without Color, a waveform's unplayed bars are outlines, and its played ones the same")
    func waveformOutlinesUnplayed() throws {
        let palette = Theme.solid.palette(for: .light)
        func drawn(differentiatesWithoutColor: Bool) throws -> (played: Int, unplayed: Int) {
            let view = WaveformBars(levels: Array(repeating: 1, count: 24), progress: 0.5)
                .frame(width: 200)
                .padding(8)
                .theme(.solid)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            let columns = 0..<pixels.width
            return (
                pixels.count(of: palette.accent.text, inColumns: columns),
                pixels.count(of: palette.icon, inColumns: columns)
            )
        }
        let filled = try drawn(differentiatesWithoutColor: false)
        let outlined = try drawn(differentiatesWithoutColor: true)
        #expect(filled.unplayed > 0)
        #expect(outlined.unplayed < filled.unplayed)
        #expect(outlined.played == filled.played)
    }
}
