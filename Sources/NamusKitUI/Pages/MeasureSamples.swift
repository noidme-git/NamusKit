import SwiftUI

/// The samples of the components that measure or set out values: the scale indicator, the threshold note, the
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
    case comparisonTable
}

/// One of the measuring samples, drawn with the theme above it.
struct MeasureSampleView: View {
    let sample: MeasureSample

    private static let width: CGFloat = 340
    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    static let columns = ["Size", "Chest", "Waist"].map { DataTable.Column(id: $0, title: Text(verbatim: $0)) }
    static let rows = [
        DataTable.Row(id: "s", header: Text(verbatim: "S"), cells: [Text(verbatim: "91 cm"), Text(verbatim: "76 cm")]),
        DataTable.Row(id: "m", header: Text(verbatim: "M"), cells: [Text(verbatim: "96 cm"), Text(verbatim: "81 cm")]),
        DataTable.Row(id: "l", header: Text(verbatim: "L"), cells: [Text(verbatim: "101 cm"), nil])
    ]
    static let units = ["cm", "in"].map { DataTable.UnitOption(id: $0, title: Text(verbatim: $0)) }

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
                unit: .constant("cm")
            ) { _ in }
            .frame(width: Self.width)
        case .comparisonTable:
            ComparisonTable(
                Self.comparedItems,
                attributes: Self.comparedAttributes,
                attributesTitle: Text(verbatim: "Features"),
                highlightedItem: "plus"
            ) { _ in }
            .frame(width: Self.width)
        }
    }
}

extension MeasureSampleView {
    /// The comparison sample's things: three plans, two with pictures.
    static let comparedItems = [
        ComparisonTable.Item(id: "basic", title: Text(verbatim: "Basic"), image: ImageReference(id: "basic")),
        ComparisonTable.Item(id: "plus", title: Text(verbatim: "Plus"), image: ImageReference(id: "plus")),
        ComparisonTable.Item(id: "pro", title: Text(verbatim: "Pro"))
    ]
    /// The comparison sample's attributes: one without a value for every plan, and one the same for every plan, the
    /// only one not set apart as differing.
    static let comparedAttributes = [
        ComparisonTable.Attribute(id: "price", title: Text(verbatim: "Price"), values: [
            "basic": Text(verbatim: "₹199"), "plus": Text(verbatim: "₹299"), "pro": Text(verbatim: "₹499")
        ]),
        ComparisonTable.Attribute(id: "screens", title: Text(verbatim: "Screens"), values: [
            "basic": Text(verbatim: "1"), "plus": Text(verbatim: "2"), "pro": Text(verbatim: "4")
        ]),
        ComparisonTable.Attribute(id: "offline", title: Text(verbatim: "Offline"), values: [
            "plus": Text(verbatim: "Yes"), "pro": Text(verbatim: "Yes")
        ]),
        ComparisonTable.Attribute(id: "ads", title: Text(verbatim: "Ad-free"), values: [
            "basic": Text(verbatim: "Yes"), "plus": Text(verbatim: "Yes"), "pro": Text(verbatim: "Yes")
        ])
    ]
}
