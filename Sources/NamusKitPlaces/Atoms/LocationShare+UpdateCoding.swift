import Foundation

// How an update is written for the receiving side, which may run on another platform: one flat object with a format
// version and a kind, and every date as seconds since 1970, whatever the encoder's date strategy.
//
//     {"version": 1, "sequence": 3, "date": 1767225600, "endDate": 1767229200,
//      "kind": "location", "location": {"latitude": 51.5, "longitude": -0.12, "accuracy": 25, "date": 1767225590}}
//     {"version": 1, "sequence": 4, "date": 1767225900, "endDate": 1767229200,
//      "kind": "ended", "reason": "stopped"}
//
// A reason is one of "expired", "stopped", "authorizationRevoked" and "locationUnavailable". Accuracy is in metres,
// latitude and longitude in degrees on WGS 84.
extension LocationShare.Update {
    /// The version of the form updates are written in. It changes only when a reader of the old form can't read the
    /// new one, so a reader rejects an update of any other version; a field added that old readers can skip doesn't
    /// change it.
    public static let formatVersion = 1

    private enum CodingKeys: String, CodingKey {
        case version, sequence, date, endDate, kind, location, reason
    }

    private enum LocationKeys: String, CodingKey {
        case latitude, longitude, accuracy, date
    }

    private enum Kind: String, Codable {
        case location
        case ended
    }

    /// Decodes an update written in the form of ``formatVersion``.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the version isn't ``formatVersion``, the kind or reason is unknown,
    ///   or the location's coordinate or accuracy is out of range; another `DecodingError` when a field is missing.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.formatVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .version,
                in: container,
                debugDescription: "An update of format version \(version); this reads version \(Self.formatVersion)."
            )
        }
        let content: LocationShare.Content = switch try container.decode(Kind.self, forKey: .kind) {
        case .location: .location(try Self.decodeLocation(from: container))
        case .ended: .ended(try container.decode(LocationShare.EndReason.self, forKey: .reason))
        }
        self.init(
            sequence: try container.decode(Int.self, forKey: .sequence),
            content: content,
            endDate: Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .endDate)),
            date: Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .date))
        )
    }

    /// Encodes the update in the form of ``formatVersion``.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .version)
        try container.encode(sequence, forKey: .sequence)
        try container.encode(date.timeIntervalSince1970, forKey: .date)
        try container.encode(endDate.timeIntervalSince1970, forKey: .endDate)
        switch content {
        case .location(let location):
            try container.encode(Kind.location, forKey: .kind)
            var fields = container.nestedContainer(keyedBy: LocationKeys.self, forKey: .location)
            try fields.encode(location.coordinate.latitude, forKey: .latitude)
            try fields.encode(location.coordinate.longitude, forKey: .longitude)
            try fields.encode(location.accuracy.meters, forKey: .accuracy)
            try fields.encode(location.date.timeIntervalSince1970, forKey: .date)
        case .ended(let reason):
            try container.encode(Kind.ended, forKey: .kind)
            try container.encode(reason, forKey: .reason)
        }
    }

    private static func decodeLocation(from container: KeyedDecodingContainer<CodingKeys>) throws -> Location {
        let fields = try container.nestedContainer(keyedBy: LocationKeys.self, forKey: .location)
        let latitude = try fields.decode(Double.self, forKey: .latitude)
        let longitude = try fields.decode(Double.self, forKey: .longitude)
        guard let coordinate = Coordinate(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorruptedError(
                forKey: .latitude,
                in: fields,
                debugDescription: "A latitude from -90 to 90 and a longitude from -180 to 180 were expected."
            )
        }
        let accuracy = Distance.meters(try fields.decode(Double.self, forKey: .accuracy))
        guard Location.isAccuracy(accuracy) else {
            throw DecodingError.dataCorruptedError(
                forKey: .accuracy,
                in: fields,
                debugDescription: "An accuracy is a number of metres from zero to half the Earth's circumference."
            )
        }
        let date = Date(timeIntervalSince1970: try fields.decode(Double.self, forKey: .date))
        return Location(coordinate: coordinate, accuracy: accuracy, date: date)
    }
}
