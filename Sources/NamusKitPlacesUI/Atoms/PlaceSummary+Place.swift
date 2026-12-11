import NamusKitUI
import SwiftUI

extension PlaceSummary {
    /// The summary NamusKitUI's place views show for `place`: its name and address as they are, its symbol and
    /// snapshot, and the distance only as far as it's honest: none under a floor above 1 km, where the summary's
    /// views would read it as "Less than 1 km".
    ///
    /// - Parameters:
    ///   - place: The place.
    ///   - distance: How far it is from the person, rounded for their location's precision; nil to show none, as while
    ///     their location isn't known.
    public init(_ place: Place, distance: ApproximateDistance?) {
        self.init(
            id: place.id,
            name: Text(verbatim: place.name),
            address: place.address.map { Text(verbatim: $0) },
            distance: distance?.summaryDistance,
            systemImage: place.systemImage,
            snapshot: place.snapshot
        )
    }
}
