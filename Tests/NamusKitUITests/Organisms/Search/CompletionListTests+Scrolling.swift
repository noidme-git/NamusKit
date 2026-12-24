#if os(macOS)
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where the rows scroll to in less room than they take: drawn once they've settled in a window, since a scroll view
/// drawn alone shows its top.
extension CompletionListTests {
    /// The rows of pixels, top first, that show each probe colour, `view` settled in a window in the solid theme.
    static func settledProbeRows(_ view: some View) throws -> (red: [Int], blue: [Int]) {
        let pixels = try ComponentDirection.drawSettled(view, in: .solid, direction: .leftToRight)
        return (pixels.rows(showing: ComponentDirection.red), pixels.rows(showing: ComponentDirection.blue))
    }

    @Test("Scrolled to the end of its room, its last row shows inside it, so every row can be reached")
    func reachesItsLastRow() throws {
        let end = try Self.settledProbeRows(Self.shortPanel(highlighted: nil).defaultScrollAnchor(.bottom))
        #expect(!end.blue.isEmpty && end.blue.allSatisfy(Self.shortRoom.contains), "the last row shows inside it")
        #expect(end.red.isEmpty, "the first row has scrolled away")
    }

    @Test("A row the keyboard highlights past its room is scrolled into view as it's highlighted")
    func keepsTheHighlightInView() throws {
        let moved = try Self.settledProbeRows(Self.shortPanel(highlighted: Self.many.count - 1))
        #expect(!moved.blue.isEmpty && moved.blue.allSatisfy(Self.shortRoom.contains), "the highlighted row shows")
        let first = try Self.settledProbeRows(Self.shortPanel(highlighted: 0))
        #expect(!first.red.isEmpty && first.red.allSatisfy(Self.shortRoom.contains), "the first row stays in view")
        #expect(first.blue.isEmpty)
    }
}
#endif
