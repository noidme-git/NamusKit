import NamusKitUI
import SwiftUI

/// The featured product's size chart, in a sheet of its own: the garment's chest and length in each size, in
/// centimetres or inches, with the size chosen highlighted, sold out or not.
struct ProductSizeChart: View {
    /// The row of the size chosen; nil before one is chosen.
    let highlightedRow: Int?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var unit = SampleShop.SizeChartUnit.centimetres.rawValue

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing.medium) {
                    DataTable(
                        columns: SampleShop.sizeChartColumns,
                        rows: SampleShop.sizeChart(in: SampleShop.SizeChartUnit(rawValue: unit) ?? .centimetres),
                        highlightedRow: highlightedRow,
                        units: SampleShop.sizeChartUnits,
                        unit: $unit
                    )
                    Text(verbatim: "Measured flat across the garment, not on the body.")
                        .textRole(.secondary)
                }
                .padding(theme.spacing.medium)
            }
            .navigationTitle(Text(verbatim: "Size Chart"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String("Close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
