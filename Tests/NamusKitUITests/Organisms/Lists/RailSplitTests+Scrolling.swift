#if os(macOS)
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Which entry a rail split keeps in view: drawn once it has settled in a window, since a scroll view drawn alone shows
/// its start.
extension RailSplitTests {
    /// Twenty aisles, the last chosen: its entry the red probe, every other entry blue.
    static func longSplit(textSize: DynamicTypeSize) -> some View {
        RailSplit(items: aisles(20), selection: .constant("aisle-19")) { aisle in
            ComponentDirection.probe(aisle.id == "aisle-19" ? ComponentDirection.red : ComponentDirection.blue)
        } pane: { _ in
            Text(verbatim: "Pane")
        }
        .frame(width: 360, height: 400)
        .environment(\.dynamicTypeSize, textSize)
    }

    /// The rail and the chips started at their first entry whatever was chosen, so a category the app restored far down
    /// the list showed nothing on screen that said which one the pane was for.
    @Test(
        "The chosen entry is scrolled into view as the split shows, in the rail and in the chips, in both directions",
        arguments: [DynamicTypeSize.large, .accessibility3], ComponentDirection.directions
    )
    func showsTheChosenEntry(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        let split = Self.longSplit(textSize: textSize)
        let pixels = try ComponentDirection.drawSettled(split, in: .solid, direction: direction)
        #expect(pixels.centreColumn(of: ComponentDirection.red) != nil, "\(textSize), \(direction)")
    }
}
#endif
