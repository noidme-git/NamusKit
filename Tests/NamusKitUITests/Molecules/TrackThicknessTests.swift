import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every component that draws a track draws it through the kit's filled track, so the track's thickness, a token of
/// the track's own, reaches each of them, and no component keeps a thickness of its own.
@MainActor
struct TrackThicknessTests {
    /// A component that draws a track, with nothing filled, so the track's empty colour shows near its trailing end.
    enum User: CaseIterable, Sendable {
        case rangeSlider, scaleIndicator, capacityGauge, pageIndicator

        /// The component, 200 points wide.
        @MainActor @ViewBuilder
        var view: some View {
            switch self {
            case .rangeSlider:
                RangeSlider(String("Distance"), value: .constant(1.0), in: 1...100, format: .number)
                    .componentTokens(\.rangeSlider, RangeSliderTokens(showsValues: false))
                    .frame(width: 200)
            case .scaleIndicator:
                ScaleIndicator(
                    value: 0,
                    leading: Text(verbatim: "Small"),
                    trailing: Text(verbatim: "Large"),
                    accessibilityValue: Text(verbatim: "Small")
                )
                .frame(width: 200)
            case .capacityGauge:
                Gauge(value: 0) {
                    Text(verbatim: "Claimed")
                }
                .gaugeStyle(.capacity)
                .frame(width: 200)
            case .pageIndicator:
                PageIndicator(count: 2, selection: .constant(0), style: .segments(progress: 0))
                    .frame(width: 200)
            }
        }
    }

    @Test("A range slider's, a scale's, a capacity gauge's and a page indicator's tracks take the track's thickness",
          arguments: User.allCases)
    func thickness(user: User) throws {
        let empty = Theme.solid.palette(for: .light).fill
        func rows(_ tokens: FilledTrackTokens) throws -> Int {
            let pixels = try ComponentDirection.draw(
                user.view.componentTokens(\.filledTrack, tokens),
                in: .solid,
                direction: .leftToRight
            )
            // Drawn with 8 points of room around it, at two pixels a point: 170 points in is near the track's end,
            // clear of its round end, a thumb, a marker and the words.
            let column = (8 + 170) * 2
            return (0..<pixels.height).filter { pixels.shows(empty, column: column, row: $0) }.count
        }
        // At two pixels a point, give or take a pixel where an edge falls between two.
        #expect((7...9).contains(try rows(FilledTrackTokens())), "4 points thick")
        #expect((19...21).contains(try rows(FilledTrackTokens(thickness: 10))), "10 points thick")
    }
}
