import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The paged feed on a phone held sideways, where the safe area runs down both sides, past the sensor housing and the
/// rounded corners: each page reaches under it, edge to edge, while the app's overlay keeps clear of it at the sides
/// and at the foot, at the screen's margin from where it ends.
extension PagedFeedTemplateTests {
    /// A phone's safe area held sideways: the sensor housing's side, the other side, and the home indicator's foot.
    private static let sideways = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
    /// The screen held sideways, in points.
    private static let sidewaysScreen = CGSize(width: 844, height: 390)

    /// An item of a feed: a clip, by its number.
    private struct SidewaysClip: Identifiable {
        let id: Int
    }

    @Test(
        "Held sideways, the overlay keeps clear of the safe area at the sides and the foot, the page reaching under it",
        arguments: ComponentDirection.directions
    )
    func overlayKeepsClearOfTheSafeArea(direction: LayoutDirection) throws {
        let feed = PagedFeedTemplate([10, 11].map(SidewaysClip.init), position: .constant(nil)) { _ in
            Text(verbatim: "A clip")
        } page: { _, _, _ in
            Color(ComponentDirection.blue)
        } overlay: { _ in
            Color(ComponentDirection.red)
                .frame(height: 30)
        }
        let screen = feed
            .safeAreaPadding(Self.sideways)
            .frame(width: Self.sidewaysScreen.width, height: Self.sidewaysScreen.height)
        let pixels = try TemplateDrawing.draw(screen, direction: direction)
        let theme = ResolvedTheme(theme: Theme.Family.solid.theme, settings: .standard)
        // The screen's margin where the template is laid out: inside the safe area, as wide as it leaves.
        let margin = TemplateArrangement(
            width: Self.sidewaysScreen.width - Self.sideways.leading - Self.sideways.trailing,
            sizeClass: nil,
            layout: theme.layout,
            stacksContent: false
        ).margin
        let overlay = try #require(pixels.columnSpan(showing: ComponentDirection.red), "no overlay")
        #expect(overlay.lowerBound == Int(Self.sideways.leading + margin), "the margin from the left side's safe area")
        #expect(
            overlay.upperBound == pixels.width - 1 - Int(Self.sideways.trailing + margin),
            "the margin from the right side's safe area"
        )
        let foot = try #require(pixels.rowSpan(showing: ComponentDirection.red)).upperBound
        #expect(foot == pixels.height - 1 - Int(Self.sideways.bottom + theme.spacing.medium), "clear of the foot")
        // The page under it, edge to edge: at both sides and under the home indicator.
        #expect(pixels.shows(ComponentDirection.blue, column: 0, row: 0))
        #expect(pixels.shows(ComponentDirection.blue, column: pixels.width - 1, row: 0))
    }
}
