#if os(macOS)
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where it scrolls to in a short space: drawn once it has settled in a window, since a scroll view drawn alone shows
/// its top.
extension CelebrationOverlayTests {
    @Test(
        "In a short space, scrolled to its end, its actions show inside the space, so they can be reached",
        arguments: Theme.Family.allCases
    )
    func reachesItsActions(family: Theme.Family) throws {
        let end = try ComponentDirection.drawSettled(
            try Self.short().defaultScrollAnchor(.bottom),
            in: family,
            direction: .leftToRight
        )
        let second = end.rows(showing: ComponentDirection.blue)
        #expect(!second.isEmpty && second.allSatisfy(Self.shortRoom.contains), "\(family): the second action shows")
    }
}
#endif
