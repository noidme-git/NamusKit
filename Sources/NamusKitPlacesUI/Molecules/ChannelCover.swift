import NamusKitPlaces

/// The nearby channels for a radius: the cell the person is in and the eight around it, all of the length whose cells
/// are at least the radius across, so together they hold everyone within the radius.
///
/// It always gives the whole block of nine, never only the cells the radius touches: which of the neighbours a circle
/// reaches would tell where in their cell the person is. Away from the poles that's nine cells; next to one, fewer.
enum ChannelCover {
    /// The length of the cells for `radius` at `latitude`: shorter towards the poles, where cells are narrower.
    static func cellLength(for radius: Distance, atLatitude latitude: Double = 0) -> Int {
        Geohash.length(covering: radius, atLatitude: latitude)
    }

    /// The coarsest precision whose locations still fall in the right cell of `length`: a district's for cells of 5
    /// characters or fewer, a neighbourhood's for 6, and exact for longer ones.
    static func precision(forCellLength length: Int) -> LocationPrecision {
        let coarse = LocationPrecision.allCases.compactMap { precision in
            precision.geohashLength.map { (precision, $0) }
        }
        let fitting = coarse.filter { $0.1 >= length }.min { $0.1 < $1.1 }
        return fitting?.0 ?? .exact
    }

    /// The channels around `coordinate` of cells `length` long: the one it's in first, then its neighbours in the
    /// order of `Geohash.Direction`.
    static func channels(around coordinate: Coordinate, length: Int) -> [NearbyChannel] {
        let cell = Geohash(coordinate, length: length)
        let neighbors = Geohash.Direction.allCases.compactMap { direction in
            cell.neighbor(direction).map { NearbyChannel(geohash: $0, direction: direction) }
        }
        return [NearbyChannel(geohash: cell, direction: nil)] + neighbors
    }

    /// Whether `radius` can make channels: finite and longer than zero.
    static func isRadius(_ radius: Distance) -> Bool {
        radius.meters.isFinite && radius > .zero
    }
}
