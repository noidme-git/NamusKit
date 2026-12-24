import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Which chip a group's one scrolling line keeps in view as its choice changes.
extension ChipGroupTests {
    /// Only a choice's first draw scrolled: one made later, past the end of the line, stayed out of view.
    @Test("A line keeps in view its first chip chosen, then each chip newly chosen, and stays put as a chip clears")
    func chipToShow() {
        let order = Self.options(["Any", "S", "M", "L", "XL"]).map(\.id)
        typealias Look = ScrollingChoiceLineLook
        #expect(Look.choiceToShow(chosen: [], in: order) == nil, "nothing chosen")
        #expect(Look.choiceToShow(chosen: ["XL", "M"], in: order) == "M", "the first in the line's order")
        #expect(Look.choiceToShow(chosen: ["M", "XL"], previously: ["M"], in: order) == "XL", "the new one")
        #expect(Look.choiceToShow(chosen: ["M"], previously: ["M", "XL"], in: order) == nil, "one cleared")
        #expect(Look.choiceToShow(chosen: ["gone"], in: order) == nil, "an option no longer offered")
    }
}

#if os(macOS)
/// Where a group's chips on one scrolling line show: drawn once they've settled in a window, since a scroll view drawn
/// alone shows its start.
extension ChipGroupTests {
    /// Eight chips on a line too narrow for them, the first a red probe and the last a blue one, choosing into
    /// `selection`.
    static func longLine(selection: Binding<String?>) -> some View {
        let options = (0..<8).map { index in
            FilterFacet.Option(id: "option-\(index)", title: lineTitle(index))
        }
        return ChipGroup(String("Day"), options: options, selection: selection, layout: .scrolling)
            .frame(width: 200)
    }

    /// The words of the chip at `index` on the long line: a probe at either end, words between.
    private static func lineTitle(_ index: Int) -> Text {
        switch index {
        case 0: ComponentDirection.probe(ComponentDirection.red)
        case 7: ComponentDirection.probe(ComponentDirection.blue)
        default: Text(verbatim: "Option \(index)")
        }
    }

    /// The probes that show once `view` has settled: the first chip's, red, and the last's, blue.
    private static func settledProbes(
        _ view: some View,
        direction: LayoutDirection = .leftToRight
    ) throws -> (first: Bool, last: Bool) {
        let pixels = try ComponentDirection.drawSettled(view, in: .solid, direction: direction)
        return (
            pixels.centreColumn(of: ComponentDirection.red) != nil,
            pixels.centreColumn(of: ComponentDirection.blue) != nil
        )
    }

    /// The line started at its leading edge whatever was chosen, so a choice past its end, such as a slot picker's
    /// later day, showed nothing on screen that said it was chosen.
    @Test(
        "A chip chosen past the end of its line is scrolled into view as the group shows",
        arguments: ComponentDirection.directions
    )
    func showsTheChosenChip(direction: LayoutDirection) throws {
        let shown = try Self.settledProbes(Self.longLine(selection: .constant("option-7")), direction: direction)
        #expect(shown.last, "the chosen chip shows")
        #expect(!shown.first, "the line has scrolled past its first chip")
    }

    @Test("With the first chip chosen, or none, the line stays at its start")
    func keepsItsStart() throws {
        for chosen in ["option-0", nil] {
            let shown = try Self.settledProbes(Self.longLine(selection: .constant(chosen)))
            #expect(shown.first, "\(chosen ?? "none")")
            #expect(!shown.last, "\(chosen ?? "none")")
        }
    }

    @Test("A choice the app moves past the end of the line, once the group shows, is scrolled into view")
    func followsTheAppsChoice() throws {
        let shown = try Self.settledProbes(MovedChoice())
        #expect(shown.last, "the chip the app chose shows")
        #expect(!shown.first)
    }
}

/// A long line of chips whose first is chosen as it shows, then the last, as an app moves a choice.
private struct MovedChoice: View {
    @State private var chosen: String? = "option-0"

    var body: some View {
        ChipGroupTests.longLine(selection: $chosen)
            .task {
                chosen = "option-7"
            }
    }
}
#endif
