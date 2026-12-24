import NamusKitUI
import SwiftUI
import Testing

/// A small screen with a phone's home indicator below its safe area: for the tests of what a bar draws there.
@MainActor
package enum BarScreen {
    /// The safe area below the bar, in points: a phone's home indicator's.
    package static let inset: CGFloat = 34

    /// `bar` in the bottom safe area inset of a screen 320 by 200 points whose own safe area ends `inset` points above
    /// its bottom, drawn in the solid theme, whose bar is opaque, with nothing else on the screen.
    package static func pixels(with bar: some View) throws -> Pixels {
        let screen = Color.clear
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .safeAreaPadding(.bottom, inset)
            .frame(width: 320, height: 200)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let image = try #require(OffscreenDrawing.image(of: screen, scale: 1))
        return try #require(Pixels(image))
    }
}
