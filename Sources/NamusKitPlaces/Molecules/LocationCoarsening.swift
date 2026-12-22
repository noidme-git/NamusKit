import Foundation

extension Location {
    /// This location made as precise as `precision`, and no more.
    ///
    /// A coarse precision snaps the coordinate to the centre of its geohash cell
    /// (``LocationPrecision/geohashLength``), so every location in the cell gives the same coordinate, and widens the
    /// accuracy to cover the whole cell, so the location still says honestly how far off it may be. A measured accuracy
    /// wider than the cell is rounded up to the cell's doubled as often as it takes, so the accuracy shows only how
    /// many times wider than the cell it was, never the device's own measure. The date stays.
    /// ``LocationPrecision/exact`` gives the location as it is.
    ///
    /// Coarsen a location before it leaves the device: someone who gets many coarse locations of a person who stays
    /// put learns only their cell, never where in it they are.
    public func coarsened(to precision: LocationPrecision) -> Location {
        guard let length = precision.geohashLength else { return self }
        return Location(snappedTo: Geohash(coordinate, length: length), from: self)
    }

    /// `location` moved to the centre of `cell`, with an accuracy that covers the cell, widened by `margin` of the
    /// cell's size beyond each edge.
    init(snappedTo cell: Geohash, from location: Location, margin: Double = 0) {
        let bounds = cell.bounds
        let center = bounds.center
        // A cell's widest edge is the one nearer the equator, so its farthest corners are there.
        let halfDiagonal = max(
            center.distance(to: Coordinate(checkedLatitude: bounds.north, longitude: bounds.east)),
            center.distance(to: Coordinate(checkedLatitude: bounds.south, longitude: bounds.east))
        )
        let cellAccuracy = halfDiagonal * (1 + 2 * margin)
        self.init(
            coordinate: center,
            accuracy: Self.accuracy(covering: location.accuracy, inStepsOf: cellAccuracy),
            date: location.date
        )
    }

    /// The smallest of `step`, twice `step`, four times `step` and so on that is at least `measured`: a coarse
    /// accuracy that takes only a few values, whatever the device measured. It stops at ``maximumAccuracy``, which
    /// covers the whole Earth.
    static func accuracy(covering measured: Distance, inStepsOf step: Distance) -> Distance {
        var meters = step.meters
        while meters < measured.meters {
            meters *= 2
        }
        return .meters(min(meters, maximumAccuracy.meters))
    }
}

extension LocationPrecision {
    /// How far past its cell's edges a location still counts as in the cell it was last shared in: a quarter of the
    /// cell, so a person who walks along an edge isn't shared as hopping from one cell to the next, which would tell
    /// where the edge is and that they're near it.
    static let cellMargin = 0.25

    /// `location` coarsened to this precision, staying in the cell `previous` was snapped to while `location` is in
    /// it or within ``cellMargin`` of it.
    ///
    /// Every location it gives has an accuracy that covers the margin too, whether the device is inside the cell or
    /// just beyond it, so the accuracy never tells that the device is near an edge.
    ///
    /// - Parameters:
    ///   - location: The device's location, as measured.
    ///   - previous: The coarsened location shared before, or nil for the first.
    func coarsen(_ location: Location, after previous: Location?) -> Location {
        guard let length = geohashLength else { return location }
        var cell = Geohash(location.coordinate, length: length)
        if let previous {
            let previousCell = Geohash(previous.coordinate, length: length)
            if previousCell.isNear(location.coordinate, margin: Self.cellMargin) {
                cell = previousCell
            }
        }
        return Location(snappedTo: cell, from: location, margin: Self.cellMargin)
    }
}
