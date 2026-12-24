#if os(macOS)
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where a swatch picker's row of tiles shows: drawn once it has settled in a window, since a scroll view drawn alone
/// shows its start.
extension SwatchPickerTileTests {
    /// Eight tiles on a row too narrow for them, the first a red probe, the last a blue one and those between grey,
    /// with `chosen` chosen.
    static func longRow(chosen: String?) -> some View {
        let options = (0..<8).map { index in
            SwatchPicker.Option(
                id: "colour\(index)",
                name: Text(verbatim: "Colour \(index)"),
                fill: .color(rowFill(index))
            )
        }
        return SwatchPicker(String("Colour"), options: options, selection: .constant(chosen))
            .swatchStyle(.tile)
            .frame(width: 240)
    }

    /// The face of the tile at `index` on the long row: a probe at either end, grey between.
    private static func rowFill(_ index: Int) -> Color {
        switch index {
        case 0: Color(ComponentDirection.red)
        case 7: Color(ComponentDirection.blue)
        default: Color(white: 0.5)
        }
    }

    /// The probes that show once `view` has settled: the first tile's, red, and the last's, blue.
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

    /// The row opened at its leading edge whatever was chosen, so a product page opened on its sixth colour showed
    /// that tile's ring and price only once the person scrolled.
    @Test(
        "A tile chosen past the edge of the row shows as the picker shows, in either direction",
        arguments: ComponentDirection.directions
    )
    func showsTheChosenTile(direction: LayoutDirection) throws {
        let shown = try Self.settledProbes(Self.longRow(chosen: "colour7"), direction: direction)
        #expect(shown.last, "the chosen tile shows")
        #expect(!shown.first, "the row has scrolled past its first tile")
    }

    @Test("With the first tile chosen, or none, the row stays at its start")
    func keepsItsStart() throws {
        for chosen in ["colour0", nil] {
            let shown = try Self.settledProbes(Self.longRow(chosen: chosen))
            #expect(shown.first, "\(chosen ?? "none")")
            #expect(!shown.last, "\(chosen ?? "none")")
        }
    }
}
#endif
