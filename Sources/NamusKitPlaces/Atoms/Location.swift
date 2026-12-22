import Foundation

/// Where a device was at a moment, and how sure it was.
///
/// A ``LocationSource`` reports these as the device moves. Before a location leaves the device, or is shown to someone
/// else, make it only as precise as it needs to be with ``coarsened(to:)``.
///
/// Like ``Coordinate``, a location isn't `CustomStringConvertible`, so it can't be written into a log by accident.
public struct Location: Sendable, Hashable, Codable {
    /// Where the device was.
    public var coordinate: Coordinate
    /// How far the device may have been from ``coordinate``: the radius of the circle around it that the device was
    /// in, as the system reports it. Never negative and never past ``maximumAccuracy``: it's set only where it's
    /// checked.
    public private(set) var accuracy: Distance
    /// When the device was there.
    public var date: Date

    /// Creates a location.
    ///
    /// - Parameters:
    ///   - coordinate: Where the device was.
    ///   - accuracy: How far the device may have been from `coordinate`.
    ///   - date: When the device was there.
    /// - Precondition: `accuracy` is from zero to ``maximumAccuracy``. A system location with a negative accuracy is
    ///   invalid: leave it out instead.
    public init(coordinate: Coordinate, accuracy: Distance, date: Date) {
        precondition(Self.isAccuracy(accuracy), "A location's accuracy is from zero to half the Earth's circumference.")
        self.coordinate = coordinate
        self.accuracy = accuracy
        self.date = date
    }

    /// Decodes a location, checking its coordinate and accuracy.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the coordinate is out of range or the accuracy is negative, not
    ///   finite or past ``maximumAccuracy``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let coordinate = try container.decode(Coordinate.self, forKey: .coordinate)
        let accuracy = try container.decode(Distance.self, forKey: .accuracy)
        let date = try container.decode(Date.self, forKey: .date)
        guard Self.isAccuracy(accuracy) else {
            throw DecodingError.dataCorruptedError(
                forKey: .accuracy,
                in: container,
                debugDescription: "An accuracy is a number of metres from zero to half the Earth's circumference."
            )
        }
        self.init(coordinate: coordinate, accuracy: accuracy, date: date)
    }

    /// The widest accuracy a location can have: half the Earth's circumference, about 20,015 km, the farthest two
    /// places can be apart. A circle that wide covers the whole Earth, so a wider one says nothing more.
    public static let maximumAccuracy = Distance.meters(Earth.meanRadius * .pi)

    /// Whether `accuracy` can be a location's: from zero to ``maximumAccuracy``. The one rule for every way a
    /// location is made: created, decoded or read from the system.
    static func isAccuracy(_ accuracy: Distance) -> Bool {
        (0...maximumAccuracy.meters).contains(accuracy.meters)
    }
}
