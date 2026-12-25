import SwiftUI
import Testing
@testable import NamusKitUI

/// Columns of one width, at the size they ask for and the size they're given.
@MainActor
struct EqualColumnsLayoutTests {
    @Test("Given a width, each column takes an equal share of it, whatever the views' ideal widths")
    func sharesWidth() {
        var measured = false
        let column = EqualColumnsLayout.columnWidth(count: 4, width: 288) {
            measured = true
            return [10, 200, 30, 40]
        }
        #expect(column == 72)
        #expect(!measured, "the views aren't measured when the width is given")
    }

    @Test("Without a finite width, each column is as wide as the widest view", arguments: [nil, CGFloat.infinity])
    func widestIdeal(width: CGFloat?) {
        #expect(EqualColumnsLayout.columnWidth(count: 3, width: width) { [40, 120, 60] } == 120)
    }

    @Test("No columns take no room, and a negative width none")
    func empty() {
        #expect(EqualColumnsLayout.columnWidth(count: 0, width: 100) { [] } == 0)
        #expect(EqualColumnsLayout.columnWidth(count: 2, width: -10) { [5, 5] } == 0)
    }

    /// The columns' words wrap at the width they're drawn at, so the layout is as tall as they are there.
    @Test(
        "At its ideal size and a given width, columns of long and short words are as tall as they draw",
        arguments: [nil, 288] as [CGFloat?]
    )
    func asksForWhatItDraws(width: CGFloat?) throws {
        let columns = EqualColumnsLayout {
            Text(verbatim: "Short")
            Text(verbatim: "Words long enough to wrap onto more than one line when shared out equally")
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Short")
        }
        let drawn = try ScriptDrawing.draw(columns, textSize: .large, width: width)
        #expect(drawn.pixels.isVisible(inside: drawn.frame))
        #expect(!drawn.overflows, "drawn outside its frame: \(drawn.reach)")
    }
}
