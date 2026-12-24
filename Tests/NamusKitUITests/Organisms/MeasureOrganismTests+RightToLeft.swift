import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The measuring organisms laid out from the leading edge: on the left left to right and mirrored right to left, in
/// every theme.
extension MeasureOrganismTests {
    @Test(
        "The sentence leads over its bar: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func thresholdRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let note = ThresholdNote(ComponentDirection.probe(ComponentDirection.red), progress: 0.4).frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: note,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The next step starts after the ring, in the card's leading half, mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func completenessRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let card = CompletenessCard(value: 0.6, nextStep: ComponentDirection.probe(ComponentDirection.red)) {}
            .frame(width: 320)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
    }
}
