import Foundation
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

    /// The featured kurta's chest and length in each size the picker offers.
    private static let sizeMeasurements = [
        SizeMeasurement(id: "s", name: "S", chest: 38, length: 41),
        SizeMeasurement(id: "m", name: "M", chest: 40, length: 42),
        SizeMeasurement(id: "l", name: "L", chest: 42, length: 43),
        SizeMeasurement(id: "xl", name: "XL", chest: 44, length: 44)
    ]

    /// The size chart's rows, one for each size the picker offers, in `unit`: converted here, by the app, since the
    /// table never converts a value.
    static func sizeChart(in unit: SizeChartUnit) -> [DataTable.Row] {
        let format = Measurement<UnitLength>.FormatStyle(
            width: .abbreviated,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
        return sizeMeasurements.map { size in
            let cells = [size.chest, size.length].map { inches in
                Text(Measurement(value: inches, unit: UnitLength.inches).converted(to: unit.length), format: format)
            }
            return DataTable.Row(id: size.id, header: Text(verbatim: size.name), cells: cells)
        }
    }
}
