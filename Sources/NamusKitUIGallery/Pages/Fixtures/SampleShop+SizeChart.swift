import Foundation
import NamusKitUI
import SwiftUI

/// The featured kurta's size chart: its chest and length in each size the picker offers, in centimetres or inches.
extension SampleShop {
    /// The units the size chart gives its measurements in.
    enum SizeChartUnit: String, CaseIterable {
        case centimetres = "cm"
        case inches = "in"

        /// The unit Foundation measures in.
        var length: UnitLength {
            switch self {
            case .centimetres: .centimeters
            case .inches: .inches
            }
        }
    }

    /// The size chart's units, as its picker offers them.
    static let sizeChartUnits = SizeChartUnit.allCases.map {
        DataTable.UnitOption(id: $0.rawValue, title: Text(verbatim: $0.rawValue))
    }

    /// The size chart's columns: each size, then the garment's chest and length.
    static let sizeChartColumns = [
        DataTable.Column(id: "size", title: Text(verbatim: "Size")),
        DataTable.Column(id: "chest", title: Text(verbatim: "Chest")),
        DataTable.Column(id: "length", title: Text(verbatim: "Length"))
    ]

    /// One size's measurements, in inches, flat across the garment.
    private struct SizeMeasurement {
        let id: String
        let name: String
        let chest: Double
        let length: Double
    }

    /// One row of the size chart: a size, and its chest and length in one unit.
    struct SizeChartRow {
        /// The size's identifier, as the size picker's option has it.
        let id: String
        /// The size's name, such as "M".
        let name: String
        /// The size's chest, then its length.
        let measurements: [Measurement<UnitLength>]
    }

    /// How the size chart writes a measurement: in the unit it's given, to the whole unit, abbreviated, such as
    /// "102 cm".
    static let sizeChartFormat = Measurement<UnitLength>.FormatStyle(
        width: .abbreviated,
        usage: .asProvided,
        numberFormatStyle: .number.precision(.fractionLength(0))
    )

    /// The featured kurta's chest and length in each size the picker offers.
    private static let sizeMeasurements = [
        SizeMeasurement(id: "s", name: "S", chest: 38, length: 41),
        SizeMeasurement(id: "m", name: "M", chest: 40, length: 42),
        SizeMeasurement(id: "l", name: "L", chest: 42, length: 43),
        SizeMeasurement(id: "xl", name: "XL", chest: 44, length: 44)
    ]

    /// Each size's chest and length in `unit`: converted here, by the app, since the table never converts a value.
    static func sizeChartMeasurements(in unit: SizeChartUnit) -> [SizeChartRow] {
        sizeMeasurements.map { size in
            SizeChartRow(id: size.id, name: size.name, measurements: [size.chest, size.length].map { inches in
                Measurement(value: inches, unit: UnitLength.inches).converted(to: unit.length)
            })
        }
    }

    /// The size chart's rows, one for each size the picker offers, in `unit`, each measurement written as
    /// ``sizeChartFormat`` writes it.
    static func sizeChart(in unit: SizeChartUnit) -> [DataTable.Row] {
        sizeChartMeasurements(in: unit).map { row in
            DataTable.Row(
                id: row.id,
                header: Text(verbatim: row.name),
                cells: row.measurements.map { Text($0, format: sizeChartFormat) }
            )
        }
    }
}
