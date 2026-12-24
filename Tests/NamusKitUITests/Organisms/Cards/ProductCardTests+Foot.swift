import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product card's foot, where the app's accessory and the cart's control share a line: what each keeps as the plus
/// becomes the wider stepper on a narrow card.
extension ProductCardTests {
    /// The app's checkbox, its words a probe five squares long.
    static func checkbox() -> some View {
        Toggle(isOn: .constant(false)) {
            ComponentDirection.probe(ComponentDirection.blue, squares: 5)
        }
        .toggleStyle(.selectionMark)
    }

    /// Beside the stepper on a grid card, the accessory was left too little room, so its words broke mid-word.
    @Test(
        "On a grid card the accessory keeps its words on one line while the stepper shows, in both directions",
        arguments: ComponentDirection.directions
    )
    func accessoryKeepsItsWidth(direction: LayoutDirection) throws {
        func wordRows(inCart quantity: Int) throws -> Int {
            let card = ProductCard(
                Self.shirt,
                cartQuantity: .constant(quantity),
                onAdd: {},
                onOpen: {},
                accessory: { Self.checkbox() }
            )
            let drawn = try ComponentDirection.draw(card.frame(width: 180), in: .solid, direction: direction)
            return drawn.rows(showing: ComponentDirection.blue).count
        }
        // Beside the plus, the words fit on one line.
        let besidePlus = try wordRows(inCart: 0)
        let withStepper = try wordRows(inCart: 2)
        #expect(besidePlus > 0, "\(direction)")
        #expect(
            withStepper < besidePlus * 3 / 2,
            "one line, not two: \(withStepper) rows, \(besidePlus) beside the plus"
        )
    }
}
