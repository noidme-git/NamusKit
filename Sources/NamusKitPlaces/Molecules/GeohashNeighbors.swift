import Foundation

extension Geohash {
    /// A direction from a cell to one of the eight around it.
    public enum Direction: String, Sendable, Hashable, CaseIterable {
        /// Up, towards the North Pole.
        case north
        /// Up and right.
        case northEast
        /// Right, eastwards.
        case east
        /// Down and right.
        case southEast
        /// Down, towards the South Pole.
        case south
        /// Down and left.
        case southWest
        /// Left, westwards.
        case west
        /// Up and left.
        case northWest

        /// How many cells the direction moves north and east.
        var offset: (north: Double, east: Double) {
            switch self {
            case .north: (1, 0)
            case .northEast: (1, 1)
            case .east: (0, 1)
            case .southEast: (-1, 1)
            case .south: (-1, 0)
            case .southWest: (-1, -1)
            case .west: (0, -1)
            case .northWest: (1, -1)
            }
        }
    }

    /// The cell of the same length next to this one in `direction`, or nil when that would cross a pole. Cells wrap
    /// around the 180th meridian: the cell east of one on its western side is on its eastern side.
    public func neighbor(_ direction: Direction) -> Geohash? {
        let bounds = bounds
        let center = bounds.center
        let latitude = center.latitude + direction.offset.north * bounds.height
        guard (-90...90).contains(latitude) else { return nil }
        var longitude = center.longitude + direction.offset.east * bounds.width
        if longitude > 180 {
            longitude -= 360
        } else if longitude < -180 {
            longitude += 360
        }
        return Geohash(Coordinate(checkedLatitude: latitude, longitude: longitude), length: length)
    }

    /// The cells of the same length around this one, in the order of ``Direction``: eight, or five next to a pole.
    public var neighbors: [Geohash] {
        Direction.allCases.compactMap(neighbor)
    }

    /// The longest geohash whose cells, at `latitude`, are at least `radius` across in both directions.
    ///
    /// The cell a point is in and the eight around it then cover everything within `radius` of the point, which makes
    /// it the length for nearby channels and searches: see ``cells(covering:)``. Cells get narrower towards the poles,
    /// so the same radius needs a shorter geohash there. A radius wider than a cell of one character gives 1.
    ///
    /// - Parameters:
    ///   - radius: How far the cells need to reach.
    ///   - latitude: Where the cells are, in degrees; the equator by default.
    public static func length(covering radius: Distance, atLatitude latitude: Double = 0) -> Int {
        let clamped = min(max(latitude.isFinite ? latitude : 0, -90), 90)
        let cosine = max(cos(clamped * .pi / 180), 0)
        for length in stride(from: maximumLength, through: 1, by: -1) {
            let size = cellSize(length: length)
            let height = size.height * Earth.metersPerDegree
            let width = size.width * Earth.metersPerDegree * cosine
            if min(height, width) >= radius.meters {
                return length
            }
        }
        return 1
    }

    /// The cells that together cover `region`: the one its centre is in first, then the others that come within its
    /// radius, all of the length ``length(covering:atLatitude:)`` gives for it.
    ///
    /// Use them for nearby channels: a person subscribes to the cells around them, and posts to the cell they're in,
    /// so they hear everyone within the radius without anyone sending where they are. Away from the poles they're the
    /// cell and up to eight around it, and a cell that only nearly touches the circle may be among them; near a pole,
    /// where cells are slivers, at most ``maximumCoveringCells``.
    public static func cells(covering region: Region) -> [Geohash] {
        let length = length(covering: region.radius, atLatitude: region.center.latitude)
        return search(region, length: length, limit: maximumCoveringCells).cells
    }

    /// The cells of `length` that come within `region`: the one its centre is in first, then the others ring by ring
    /// outwards, each cell's neighbours in the order of ``Direction``, so equal areas always give the same cells in
    /// the same order. Nil when that takes more than `limit` cells, so a caller can choose a coarser length rather
    /// than get a partial cover, and when no geohash has `length` or `limit` is below 1.
    ///
    /// A cell that only nearly touches the circle may be among them. A longer length reads less beyond the circle, in
    /// more cells: take the longest that fits a relay's limit on a filter's values, trying shorter ones while this
    /// gives nil.
    ///
    /// ```swift
    /// let cells = (3...6).reversed().lazy.compactMap { Geohash.cells(covering: area, length: $0, limit: 40) }.first
    /// ```
    ///
    /// - Parameters:
    ///   - region: The area: a centre and a radius.
    ///   - length: The cells' length, from 1 to ``maximumLength``.
    ///   - limit: The most cells to give: ``maximumCoveringCells`` by default.
    public static func cells(covering region: Region, length: Int, limit: Int = maximumCoveringCells) -> [Geohash]? {
        guard (1...maximumLength).contains(length), limit > 0 else { return nil }
        let covering = search(region, length: length, limit: limit)
        return covering.isComplete ? covering.cells : nil
    }

    /// The breadth-first search both coverings share: the cells of `length` that come within `region`'s radius of its
    /// centre, the centre's first, then ring by ring, at most `limit` of them, and whether that's all of them.
    ///
    /// - Precondition: `length` is from 1 to ``maximumLength`` and `limit` is at least 1.
    static func search(_ region: Region, length: Int, limit: Int) -> (cells: [Geohash], isComplete: Bool) {
        let start = Geohash(region.center, length: length)
        // A cell counts when its nearest point is within the radius, with a metre to spare for rounding.
        let reach = region.radius + .meters(1)
        var found = [start]
        var seen: Set = [start]
        var next = 0
        while next < found.count {
            for neighbor in found[next].neighbors where seen.insert(neighbor).inserted {
                guard neighbor.distance(from: region.center) <= reach else { continue }
                guard found.count < limit else { return (found, false) }
                found.append(neighbor)
            }
            next += 1
        }
        return (found, true)
    }

    /// How far `coordinate` is from the nearest point of this cell, along the Earth's surface: zero when it's inside.
    func distance(from coordinate: Coordinate) -> Distance {
        let bounds = bounds
        guard !(bounds.west...bounds.east).contains(coordinate.longitude) else {
            // Due north or south of the cell, or in it: the nearest point is along the coordinate's own meridian.
            let latitude = min(max(coordinate.latitude, bounds.south), bounds.north)
            return coordinate.distance(to: Coordinate(checkedLatitude: latitude, longitude: coordinate.longitude))
        }
        // To one side: the nearest point is on the western or the eastern edge, a stretch of a meridian, and on a
        // sphere it can lie poleward of the coordinate's own latitude, so it's worked out on the great circle.
        return min(
            Self.distance(from: coordinate, toMeridian: bounds.west, bounds),
            Self.distance(from: coordinate, toMeridian: bounds.east, bounds)
        )
    }

    /// How far `coordinate` is from the nearest point of the meridian `longitude` between the latitudes of `bounds`.
    ///
    /// Along a whole meridian circle the distance from `coordinate` is least at the foot of the perpendicular from
    /// it, the latitude whose tangent is the coordinate's over the cosine of the longitude between them, and grows
    /// away from there. So on a stretch of the meridian the nearest point is that foot when the stretch holds it, and
    /// otherwise one of the stretch's ends: whichever is nearer, which on the far side of the Earth needn't be the end
    /// nearer the foot in latitude.
    static func distance(from coordinate: Coordinate, toMeridian longitude: Double, _ bounds: Bounds) -> Distance {
        let latitude = coordinate.latitude * .pi / 180
        let deltaLongitude = (longitude - coordinate.longitude) * .pi / 180
        let foot = atan2(sin(latitude), cos(latitude) * cos(deltaLongitude)) * 180 / .pi
        var nearest = min(
            coordinate.distance(to: Coordinate(checkedLatitude: bounds.south, longitude: longitude)),
            coordinate.distance(to: Coordinate(checkedLatitude: bounds.north, longitude: longitude))
        )
        if (bounds.south...bounds.north).contains(foot) {
            nearest = min(nearest, coordinate.distance(to: Coordinate(checkedLatitude: foot, longitude: longitude)))
        }
        return nearest
    }

    /// Whether `coordinate` is in this cell or near it: within `margin` of a cell's height or width beyond its edges.
    func isNear(_ coordinate: Coordinate, margin: Double) -> Bool {
        let bounds = bounds
        let center = bounds.center
        let north = abs(coordinate.latitude - center.latitude)
        let east = abs(remainder(coordinate.longitude - center.longitude, 360))
        return north <= bounds.height * (0.5 + margin) && east <= bounds.width * (0.5 + margin)
    }

    /// The height and width, in degrees, of every cell of `length` characters.
    static func cellSize(length: Int) -> (height: Double, width: Double) {
        let bits = 5 * length
        let longitudeBits = (bits + 1) / 2
        let latitudeBits = bits / 2
        return (180 / pow(2, Double(latitudeBits)), 360 / pow(2, Double(longitudeBits)))
    }

    /// The most cells ``cells(covering:)`` gives, and ``cells(covering:length:limit:)`` unless it's given a limit: a
    /// bound for a circle around a pole, where cells are slivers.
    public static let maximumCoveringCells = 64
}
