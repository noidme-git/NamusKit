import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A bar put in a screen's bottom safe area inset stopped above the inset, so content scrolling under it showed through
/// a strip below it, above the home indicator.
@MainActor
struct SurfaceSafeAreaTests {
    /// A bar's content: a line of padding with nothing drawn on it.
    static var content: some View {
        Color.clear.frame(height: 44)
    }

    @Test("A surface extended into the bottom edge reaches the screen's bottom; one that isn't stops above the inset")
    func reachesBottom() throws {
        let extended = try BarScreen.pixels(with: Self.content.surface(.bar, extendingInto: .bottom))
        let bottom = extended.height - 1
        let middle = extended.width / 2
        #expect(extended.colour(column: middle, row: bottom).alpha == 255, "the bar's fill under the home indicator")
        #expect(extended.colour(column: middle, row: bottom - Int(BarScreen.inset) - 10).alpha == 255, "and on the bar")
        let kept = try BarScreen.pixels(with: Self.content.surface(.bar))
        #expect(kept.colour(column: middle, row: bottom).alpha == 0, "a surface not extended keeps to its view")
        #expect(kept.colour(column: middle, row: bottom - Int(BarScreen.inset) - 10).alpha == 255)
    }
}
