import NamusKitUI
import SwiftUI
import Testing

/// A phone's screen, as the tests of screen-sized views draw them: its size, the text sizes every screen is drawn at,
/// and the check that a view draws something, and only inside the screen, in both directions.
@MainActor
package enum PhoneScreen {
    /// A phone's width, in points.
    package static let width: CGFloat = 390
    /// A phone's height, in points.
    package static let height: CGFloat = 640
    /// A height, in points, at which a screen's every section is built: the templates build their sections only as
    /// they come near the screen, so a check of what a section far down applies draws the screen this tall.
    package static let wholeHeight: CGFloat = 4_000

    /// The text sizes every screen is drawn at: the default, and the largest of the accessibility sizes.
    package static let textSizes: [DynamicTypeSize] = [.large, .accessibility5]

    /// Checks that `view` draws something, and only inside a phone's screen, in `family`, in both directions, at each
    /// of ``textSizes``. A view that spills out of the screen at any of them fails: a screen's known limit belongs in
    /// its component's tests, where the component's fix removes it.
    package static func expectDraws(
        _ view: some View,
        in family: Theme.Family = .solid,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        for textSize in textSizes {
            try expectDraws(view, in: family, at: textSize, sourceLocation: sourceLocation)
        }
    }

    /// Checks that `view` draws something, and only inside a phone's screen, in `family`, in both directions, at
    /// `textSize`, which each failure names.
    private static func expectDraws(
        _ view: some View,
        in family: Theme.Family,
        at textSize: DynamicTypeSize,
        sourceLocation: SourceLocation
    ) throws {
        let screen = PixelFrame(left: 8, top: 8, width: Int(width), height: Int(height)).scaled(by: 2)
        for direction in ComponentDirection.directions {
            let pixels = try ComponentDirection.draw(
                view.environment(\.dynamicTypeSize, textSize).frame(width: width, height: height),
                in: family,
                direction: direction
            )
            let drawn = "\(family), \(direction), \(textSize)"
            #expect(pixels.isVisible(inside: screen), "\(drawn)", sourceLocation: sourceLocation)
            #expect(
                !pixels.isVisible(outside: screen),
                "\(drawn): \(pixels.reach(past: screen))",
                sourceLocation: sourceLocation
            )
        }
    }
}
