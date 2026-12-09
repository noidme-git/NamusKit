import SwiftUI
import Testing
@testable import NamusKitUI

/// A list row and a banner, titled in Hindi, Tamil and Telugu, at the default text size and the largest, at their ideal
/// width and on a narrow phone: the title shows whole, wrapped rather than cut short, over nothing but the view's
/// background, and nothing is drawn outside the view. See ``ScriptRenderingTests`` for the atoms.
@MainActor
struct ScriptRenderingMoleculeTests {
    /// A narrow phone's width less its margins, in points.
    static let narrowWidth: CGFloat = 288

    @Test(
        "A row's title, beside an avatar and a badge, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func listRow(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            ListRow(title) {
                Avatar(sample.name)
            } trailing: {
                Badge(count: 12)
            }
        }
    }

    @Test(
        "A banner's title, beside its symbol and close button, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func banner(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            Banner(title, systemImage: "wifi.slash", tone: .warning, isPresented: .constant(true))
        }
    }

    @Test(
        "A row's numbers in the script's own digits stay inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func nativeDigits(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let row = ListRow(Text(verbatim: sample.label)) {
            Avatar(sample.name)
        } trailing: {
            Badge(count: 1_000)
        }
        let drawn = try ScriptDrawing.draw(
            row,
            textSize: textSize,
            locale: sample.nativeDigits,
            width: Self.narrowWidth
        )
        #expect(drawn.pixels.isVisible(inside: drawn.frame))
        #expect(!drawn.overflows)
    }
}
