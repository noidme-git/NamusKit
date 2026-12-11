import SwiftUI
import Testing
@testable import NamusKitUI

/// A bar put in a screen's bottom safe area inset stopped above the inset, so content scrolling under it showed through
/// a strip below it, above the home indicator.
@MainActor
struct SurfaceSafeAreaTests {
    /// The safe area below the bar, in points: a phone's home indicator's.
    static let inset: CGFloat = 34

    /// `bar` in the bottom safe area inset of a screen 320 by 200 points whose own safe area ends `inset` points above
    /// its bottom, drawn in the solid theme, whose bar is opaque, with nothing else on the screen.
    static func screen(with bar: some View) throws -> Pixels {
        let screen = Color.clear
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .safeAreaPadding(.bottom, inset)
            .frame(width: 320, height: 200)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let image = try #require(OffscreenDrawing.image(of: screen, scale: 1))
        return try #require(Pixels(image))
    }

    /// A bar's content: a line of padding with nothing drawn on it.
    static var content: some View {
        Color.clear.frame(height: 44)
    }

    @Test("A surface extended into the bottom edge reaches the screen's bottom; one that isn't stops above the inset")
    func reachesBottom() throws {
        let extended = try Self.screen(with: Self.content.surface(.bar, extendingInto: .bottom))
        let bottom = extended.height - 1
        let middle = extended.width / 2
        #expect(extended.colour(column: middle, row: bottom).alpha == 255, "the bar's fill under the home indicator")
        #expect(extended.colour(column: middle, row: bottom - Int(Self.inset) - 10).alpha == 255, "and on the bar")
        let kept = try Self.screen(with: Self.content.surface(.bar))
        #expect(kept.colour(column: middle, row: bottom).alpha == 0, "a surface not extended keeps to its view")
        #expect(kept.colour(column: middle, row: bottom - Int(Self.inset) - 10).alpha == 255)
    }
}
