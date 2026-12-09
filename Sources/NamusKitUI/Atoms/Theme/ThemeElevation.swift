import SwiftUI

extension Theme {
    /// How a theme shows a surface's height: the elevation, from 0 to 4, of a ``SurfaceMaterial/solid(elevation:)``
    /// surface.
    ///
    /// A theme that shows height draws a raised surface on a shadow in a light appearance, larger the higher it is,
    /// and in a lighter tone in a dark one, where shadows don't show: up to the palette's fill at elevation 4, on which
    /// every text colour still reads. Give a theme shadows of its own with ``custom(levels:)``:
    ///
    /// ```swift
    /// let crisp = Theme.Elevation.custom(levels: [
    ///     SurfaceShadow(radius: 1, yOffset: 1, opacity: 0.12),
    ///     SurfaceShadow(radius: 3, yOffset: 2, opacity: 0.14),
    ///     SurfaceShadow(radius: 8, yOffset: 3, opacity: 0.16),
    ///     SurfaceShadow(radius: 14, yOffset: 6, opacity: 0.18)
    /// ])
    /// let theme = Theme(brand: brand, surfaces: .elevated, elevation: crisp)
    /// ```
    public enum Elevation: Sendable, Hashable {
        /// Surfaces don't show height: no shadows and no lighter tones.
        case flat
        /// Raised surfaces cast the kit's soft shadows in a light appearance, from a 2-point blur at elevation 1 to a
        /// 20-point one at 4, and take a lighter tone in a dark one.
        case raised
        /// Raised surfaces cast `levels`' shadows in a light appearance, the first at elevation 1, and take a lighter
        /// tone in a dark one, as ``raised`` does. A height past the last shadow casts the last; with no shadows, a
        /// raised surface shows its height only by its tone in the dark.
        case custom(levels: [SurfaceShadow])

        /// The heights a surface can have.
        static let heights = 0...4

        /// `level` kept within ``heights``.
        static func clamped(_ level: Int) -> Int {
            min(max(level, heights.lowerBound), heights.upperBound)
        }

        /// Whether surfaces show their height.
        var showsHeight: Bool {
            self != .flat
        }

        /// The shadow a surface at `level` casts in a light appearance, or `nil` for none.
        public func shadow(level: Int) -> SurfaceShadow? {
            let level = Self.clamped(level)
            guard level > 0 else { return nil }
            return switch self {
            case .flat: nil
            case .raised: Self.raisedShadows[level - 1]
            case .custom(let levels): levels.isEmpty ? nil : levels[min(level, levels.count) - 1]
            }
        }

        /// How far a surface at `level` moves from the palette's surface towards its fill in a dark appearance, from 0
        /// to 1.
        func lift(level: Int) -> Double {
            showsHeight ? Double(Self.clamped(level)) / Double(Self.heights.upperBound) : 0
        }

        /// The kit's shadows, at elevations 1 to 4.
        private static let raisedShadows = [
            SurfaceShadow(radius: 2, yOffset: 1, opacity: 0.08),
            SurfaceShadow(radius: 6, yOffset: 2, opacity: 0.10),
            SurfaceShadow(radius: 12, yOffset: 4, opacity: 0.12),
            SurfaceShadow(radius: 20, yOffset: 8, opacity: 0.14)
        ]
    }
}

/// A raised surface's shadow, which shows in a light appearance only: black at an opacity, blurred and dropped below
/// the surface.
public struct SurfaceShadow: Sendable, Hashable {
    /// How far the shadow spreads, in points; a negative value, or one that isn't a number, is kept at 0.
    public var radius: CGFloat {
        didSet { radius = TokenSafety.length(radius) }
    }
    /// How far below the surface it falls, in points.
    public var yOffset: CGFloat
    /// How dark it is, from 0 to 1; a value outside that range is kept within it.
    public var opacity: Double {
        didSet { opacity = Self.fraction(opacity) }
    }

    /// Creates a shadow.
    ///
    /// - Parameters:
    ///   - radius: How far the shadow spreads, in points.
    ///   - yOffset: How far below the surface it falls, in points.
    ///   - opacity: How dark it is, from 0 to 1.
    public init(radius: CGFloat, yOffset: CGFloat, opacity: Double) {
        self.radius = TokenSafety.length(radius)
        self.yOffset = yOffset
        self.opacity = Self.fraction(opacity)
    }

    /// The shadow's colour: black at its opacity in a light appearance, nothing in a dark one.
    var color: Color {
        Color(LightAppearanceShadow(opacity: opacity))
    }

    /// `value` kept from 0 to 1; 0 when it isn't a number.
    private static func fraction(_ value: Double) -> Double {
        value.isNaN ? 0 : min(max(value, 0), 1)
    }
}

/// Black at `opacity` in a light appearance and clear in a dark one, resolved where it's drawn.
private struct LightAppearanceShadow: ShapeStyle, Hashable {
    let opacity: Double

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Color.Resolved(red: 0, green: 0, blue: 0, opacity: environment.colorScheme == .dark ? 0 : Float(opacity))
    }
}
