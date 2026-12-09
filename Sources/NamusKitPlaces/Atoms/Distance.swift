import Foundation

/// A length along the ground, such as how far apart two places are, a region's radius or how accurate a location is.
///
/// ```swift
/// let radius: Distance = .meters(150)
/// let commute = home.distance(to: work)
/// if commute > .kilometers(10) { … }
/// ```
///
/// Show a distance with Foundation's formatters through ``measurement``, which follow the person's units and language.
/// To show how far away someone else is, round it first with ``rounded(for:)``, so the screen never says more than
/// the locations it came from know.
public struct Distance: Sendable, Hashable, Comparable, AdditiveArithmetic, Codable {
    /// The length in metres.
    public var meters: Double

    /// Creates a distance of `meters` metres.
    public init(meters: Double) {
        self.meters = meters
    }

    /// A distance of `value` metres.
    public static func meters(_ value: Double) -> Distance {
        Distance(meters: value)
    }

    /// A distance of `value` kilometres.
    public static func kilometers(_ value: Double) -> Distance {
        Distance(meters: value * 1_000)
    }

    /// No distance at all.
    public static let zero = Distance(meters: 0)

    /// The length in kilometres.
    public var kilometers: Double {
        meters / 1_000
    }

    /// The distance as a Foundation measurement, to format in the person's units:
    /// `distance.measurement.formatted(.measurement(width: .abbreviated, usage: .road))`.
    public var measurement: Measurement<UnitLength> {
        Measurement(value: meters, unit: .meters)
    }

    /// Whether `lhs` is shorter than `rhs`.
    public static func < (lhs: Distance, rhs: Distance) -> Bool {
        lhs.meters < rhs.meters
    }

    /// The two distances end to end.
    public static func + (lhs: Distance, rhs: Distance) -> Distance {
        Distance(meters: lhs.meters + rhs.meters)
    }

    /// How much longer `lhs` is than `rhs`: negative when it's shorter.
    public static func - (lhs: Distance, rhs: Distance) -> Distance {
        Distance(meters: lhs.meters - rhs.meters)
    }

    /// The distance `factor` times over.
    public static func * (lhs: Distance, factor: Double) -> Distance {
        Distance(meters: lhs.meters * factor)
    }

    /// Decodes a distance written as a number of metres.
    public init(from decoder: any Decoder) throws {
        meters = try decoder.singleValueContainer().decode(Double.self)
    }

    /// Encodes the distance as a number of metres.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(meters)
    }
}
