import SwiftUI
import Testing
@testable import NamusKitUI

/// A column as wide as its widest view would like, up to the width it's offered.
@MainActor
struct SnugColumnLayoutTests {
    @Test("Offered more room than its views would like, the column stays as wide as the widest of them")
    func snug() {
        #expect(SnugColumnLayout.columnWidth(offered: 300, idealWidths: [120, 80]) == 120)
    }

    @Test("Offered less, the column takes the width offered, where long words wrap")
    func wraps() {
        #expect(SnugColumnLayout.columnWidth(offered: 100, idealWidths: [120, 80]) == 100)
    }

    @Test("Without a finite width, the column is as wide as the widest view", arguments: [nil, CGFloat.infinity])
    func widestIdeal(offered: CGFloat?) {
        #expect(SnugColumnLayout.columnWidth(offered: offered, idealWidths: [40, 120, 60]) == 120)
    }

    @Test("No views take no room, and a negative width none")
    func empty() {
        #expect(SnugColumnLayout.columnWidth(offered: 100, idealWidths: []) == 0)
        #expect(SnugColumnLayout.columnWidth(offered: -10, idealWidths: [5]) == 0)
        #expect(SnugColumnLayout.stacked([], spacing: 4) == SnugColumnLayout.Stacked(tops: [], height: 0))
    }

    @Test("Views stack from the top, the spacing between each and the next, and none after the last")
    func stacks() {
        let stacked = SnugColumnLayout.stacked([20, 10, 5], spacing: 4)
        #expect(stacked == SnugColumnLayout.Stacked(tops: [0, 24, 38], height: 43))
    }

    /// The fault this layout fixes: a stack fixed at its ideal width keeps long words on one line, past the screen.
    @Test(
        "Long words wrap at the width offered, and a view that fills its width spans the column, all inside it",
        arguments: [nil, 160] as [CGFloat?]
    )
    func drawsInside(width: CGFloat?) throws {
        let column = SnugColumnLayout(spacing: 4) {
            Text(verbatim: "Words long enough to wrap onto more than one line in a narrow column")
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "10:41")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        let drawn = try ScriptDrawing.draw(column, textSize: .large, width: width)
        #expect(drawn.pixels.isVisible(inside: drawn.frame))
        #expect(!drawn.overflows, "drawn outside its frame: \(drawn.reach)")
    }
}
