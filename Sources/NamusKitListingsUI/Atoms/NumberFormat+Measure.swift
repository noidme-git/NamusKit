import Foundation
import NamusKitListings
import NamusKitUI

extension NumberFormat {
    /// The format that writes a listing attribute's numbers as its measure says: the one place a listing's measure
    /// becomes NamusKitUI's format, for its filters' ranges and its facts alike.
    ///
    /// - `plain`: ``NumberFormat/number``.
    /// - `year`: ``NumberFormat/year``, never grouped: "2015".
    /// - `percent`: ``NumberFormat/percent``.
    /// - `length(unit)` and `area(unit)`: ``NumberFormat/length(_:usage:)`` and ``NumberFormat/area(_:usage:)`` in
    ///   `unit`, as provided.
    /// - `custom(symbol:)`: ``NumberFormat/unit(symbol:)``.
    ///
    /// Lengths and areas stay in the backend's unit, `.asProvided`, rather than the units the person's locale uses: a
    /// filter's steps and a listing's values are in that unit, so the numbers people see are the ones they move
    /// through and the ones the listing gave.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameter measure: What the attribute's numbers measure.
    public init(_ measure: ListingAttribute.Measure) {
        self = switch measure {
        case .plain: .number
        case .year: .year
        case .percent: .percent
        case .length(let unit): .length(unit, usage: .asProvided)
        case .area(let unit): .area(unit, usage: .asProvided)
        case .custom(let symbol): .unit(symbol: symbol)
        }
    }
}
