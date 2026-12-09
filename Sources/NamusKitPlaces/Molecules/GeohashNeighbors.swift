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
        let start = Geohash(region.center, length: length(covering: region.radius, atLatitude: region.center.latitude))
        // A cell counts when its nearest point is within the radius, with a little to spare: the nearest point is
        // worked out on the cell's edges in degrees, which can put it a fraction further than it is.
        let reach = region.radius * 1.01 + .meters(1)
        var found = [start]
        var seen: Set = [start]
        var next = 0
        while next < found.count, found.count < maximumCoveringCells {
            for neighbor in found[next].neighbors where seen.insert(neighbor).inserted {
                if neighbor.distance(from: region.center) <= reach {
                    found.append(neighbor)
                }
            }
            next += 1
        }
        return Array(found.prefix(maximumCoveringCells))
    }

    /// How far `coordinate` is from the nearest point of this cell: zero when it's inside.
    func distance(from coordinate: Coordinate) -> Distance {
        let bounds = bounds
        let latitude = min(max(coordinate.latitude, bounds.south), bounds.north)
        let longitude: Double
        if (bounds.west...bounds.east).contains(coordinate.longitude) {
            longitude = coordinate.longitude
        } else {
            let toWest = abs(remainder(coordinate.longitude - bounds.west, 360))
            let toEast = abs(remainder(coordinate.longitude - bounds.east, 360))
            longitude = toWest <= toEast ? bounds.west : bounds.east
        }
        return coordinate.distance(to: Coordinate(checkedLatitude: latitude, longitude: longitude))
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

    /// The most cells ``cells(covering:)`` gives: a bound for a circle around a pole, where cells are slivers.
    public static let maximumCoveringCells = 64
}
