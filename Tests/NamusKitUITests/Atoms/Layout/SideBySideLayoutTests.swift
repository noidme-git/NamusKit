import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Parts side by side, and one under the other at accessibility text sizes: the one place the kit decides it, drawn
/// with a wide block and a narrow one, found by their colours.
@MainActor
struct SideBySideLayoutTests {
    @Test(
        "At the default text size, the second part sits after the first on its line",
        arguments: ComponentDirection.directions
    )
    func sideBySide(direction: LayoutDirection) throws {
        let layout = Self.theme(at: .large).sideBySideLayout(spacing: 8, stackedSpacing: 4)
        let placement = try Self.placement(in: layout, direction: direction)
        #expect(placement == .after, "\(direction): \(placement)")
    }

    @Test(
        "At an accessibility text size, the second part goes under the first, at the leading edge by default",
        arguments: ComponentDirection.directions
    )
    func stacksAtTheLeadingEdge(direction: LayoutDirection) throws {
        let layout = Self.theme(at: .accessibility1).sideBySideLayout(spacing: 8, stackedSpacing: 4)
        let placement = try Self.placement(in: layout, direction: direction)
        #expect(placement == .below(.leading), "\(direction): \(placement)")
    }

    /// A centred component, such as a notice in a timeline, built its own stack beside this one to centre it.
    @Test("Asked to, the parts it stacks are centred", arguments: ComponentDirection.directions)
    func stacksCentred(direction: LayoutDirection) throws {
        let layout = Self.theme(at: .accessibility1)
            .sideBySideLayout(spacing: 8, stackedSpacing: 4, stackedAlignment: .center)
        let placement = try Self.placement(in: layout, direction: direction)
        #expect(placement == .below(.center), "\(direction): \(placement)")
    }

    /// The glass theme with text at `textSize`.
    private static func theme(at textSize: DynamicTypeSize) -> ResolvedTheme {
        ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(dynamicTypeSize: textSize))
    }

    /// Where the narrow block sits against the wide one when `layout` lays out the two, wide first, in `direction`.
    private static func placement(in layout: AnyLayout, direction: LayoutDirection) throws -> PartPlacement {
        let parts = layout {
            Color(ComponentDirection.red).frame(width: 60, height: 10)
            Color(ComponentDirection.blue).frame(width: 20, height: 10)
        }
        .padding(8)
        .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: parts, scale: 2))
        return try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: try #require(Pixels(image)),
            direction: direction
        )
    }
}
