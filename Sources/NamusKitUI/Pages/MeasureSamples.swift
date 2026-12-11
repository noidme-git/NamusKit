import SwiftUI

/// The samples of the molecules that measure or set out values: the scale indicator, the threshold note, the
/// completeness card and the data table.
enum MeasureSample: String, CaseIterable {
    case scaleIndicator
    case scaleIndicatorEnds
    case thresholdNote
    case thresholdNoteReached
    case completenessCard
    case completenessCardComplete
    case dataTable
    case dataTableUnits
}

/// One of the measuring molecules' samples, drawn with the theme above it.
struct MeasureSampleView: View {
    let sample: MeasureSample

    private static let width: CGFloat = 340
    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let columns = ["Size", "Chest", "Waist"].map { Text(verbatim: $0) }
    private static let rows = [
        DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: [Text(verbatim: "91 cm"), Text(verbatim: "76 cm")]),
        DataTable.Row(id: "m", header: Text(verbatim: "M"), cells: [Text(verbatim: "96 cm"), Text(verbatim: "81 cm")]),
        DataTable.Row(id: "l", header: Text(verbatim: "L"), cells: [Text(verbatim: "101 cm"), nil])
    ]
    private static let units = [Text(verbatim: "cm"), Text(verbatim: "in")]

    var body: some View {
        switch sample {
        case .scaleIndicator:
            ScaleIndicator(
                value: 0.62,
                leading: Text(verbatim: "Runs small"),
                center: Text(verbatim: "True to size"),
                trailing: Text(verbatim: "Runs large"),
                accessibilityValue: Text(verbatim: "Fit: slightly large")
            )
            .frame(width: Self.width)
        case .scaleIndicatorEnds:
            ScaleIndicator(
                value: 0.1,
                leading: Text(verbatim: "Mild"),
                trailing: Text(verbatim: "Very spicy"),
                accessibilityValue: Text(verbatim: "Spice: mild")
            )
            .frame(width: Self.width)
        case .thresholdNote:
            ThresholdNote(Text(verbatim: "Add ₹149 more for free delivery"), progress: 0.7)
                .frame(width: Self.width)
        case .thresholdNoteReached:
            ThresholdNote(Text(verbatim: "You've got free delivery"), progress: 1)
                .frame(width: Self.width)
        case .completenessCard:
            CompletenessCard(value: 0.6, nextStep: Text(verbatim: "Add photos")) {}
                .frame(width: Self.width)
        case .completenessCardComplete:
            CompletenessCard(value: 1, nextStep: Text(verbatim: "Add photos")) {}
                .frame(width: Self.width)
        case .dataTable:
            DataTable(columns: Self.columns, rows: Self.rows, highlightedRow: 1)
                .frame(width: Self.width)
        case .dataTableUnits:
            DataTable(
                columns: Self.columns,
                rows: Self.rows,
                highlightedColumn: 1,
                units: Self.units,
                unit: .constant(0)
            ) { _ in }
            .frame(width: Self.width)
        }
    }
}
