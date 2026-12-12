import SwiftUI
import Testing
@testable import NamusKitUI

/// The measuring molecules laid out from the leading edge: on the left left to right and mirrored right to left, in
/// every theme.
extension MeasureMoleculeTests {
    @Test(
        "The leading words come first: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func scaleRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let indicator = ScaleIndicator(
            value: 0.2,
            leading: ComponentDirection.probe(ComponentDirection.red),
            trailing: ComponentDirection.probe(ComponentDirection.blue),
            accessibilityValue: Text(verbatim: "Mild")
        )
        .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: indicator,
            family: family,
            direction: direction
        )
    }

    /// The marker is drawn in a tone nothing else in the indicator uses, so its pixels are found by their colour.
    @Test(
        "The marker runs from the leading end: near the left at 0.1 left to right, near the right right to left",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func scaleMarkerRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let indicator = ScaleIndicator(
            value: 0.1,
            leading: Text(verbatim: "Mild"),
            trailing: Text(verbatim: "Hot"),
            accessibilityValue: Text(verbatim: "Spice: mild")
        )
        .componentTokens(\.scaleIndicator, ScaleIndicatorTokens(markerTone: .danger))
        .frame(width: 300)
        let pixels = try ComponentDirection.draw(indicator, in: family, direction: direction)
        let marker = try #require(
            pixels.centreColumn(of: family.theme.palette(for: .light)[.danger].text),
            "the marker draws"
        )
        let share = marker / Double(pixels.width)
        let fromLeading = direction == .leftToRight ? share : 1 - share
        #expect(fromLeading < 0.2, "\(family), \(direction): the marker at \(marker) of \(pixels.width)")
    }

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
