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
            }
        }
    }

    /// The last hour of a countdown, a reaction a person gave and an invalid field against a focused one differed only
    /// in colour.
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
}
