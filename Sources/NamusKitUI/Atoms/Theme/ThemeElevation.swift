import SwiftUI

extension Theme {
    /// How a theme shows a surface's height: the elevation, from 0 to 4, of a ``SurfaceMaterial/solid(elevation:)``
    /// surface.
    public enum Elevation: Sendable, Hashable, CaseIterable {
        /// Surfaces don't show height: no shadows and no lighter tones.
        case flat
        /// Raised surfaces cast a soft shadow in a light appearance, larger the higher they are, and take a lighter
        /// tone in a dark one, where shadows don't show: up to the palette's fill at elevation 4, on which every text
        /// colour still reads.
        case raised

        /// The heights a surface can have.
        static let levels = 0...4

        /// `level` kept within ``levels``.
        static func clamped(_ level: Int) -> Int {
            min(max(level, levels.lowerBound), levels.upperBound)
        }

        /// The shadow a surface at `level` casts in a light appearance, or `nil` for none.
        func shadow(level: Int) -> SurfaceShadow? {
            guard self == .raised else { return nil }
            return switch Self.clamped(level) {
            case 1: SurfaceShadow(radius: 2, yOffset: 1, opacity: 0.08)
            case 2: SurfaceShadow(radius: 6, yOffset: 2, opacity: 0.10)
            case 3: SurfaceShadow(radius: 12, yOffset: 4, opacity: 0.12)
            case 4: SurfaceShadow(radius: 20, yOffset: 8, opacity: 0.14)
            default: nil
            }
        }

        /// How far a surface at `level` moves from the palette's surface towards its fill in a dark appearance, from 0
        /// to 1.
        func lift(level: Int) -> Double {
            self == .raised ? Double(Self.clamped(level)) / Double(Self.levels.upperBound) : 0
        }
    }
}

/// A raised surface's shadow, which shows in a light appearance only.
struct SurfaceShadow: Hashable {
    /// How far the shadow spreads.
    var radius: CGFloat
    /// How far below the surface it falls.
    var yOffset: CGFloat
    /// How dark it is, from 0 to 1.
    var opacity: Double

    /// The shadow's colour: black at its opacity in a light appearance, nothing in a dark one.
    var color: Color {
        Color(LightAppearanceShadow(opacity: opacity))
    }
}

/// Black at `opacity` in a light appearance and clear in a dark one, resolved where it's drawn.
private struct LightAppearanceShadow: ShapeStyle, Hashable {
    let opacity: Double

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Color.Resolved(red: 0, green: 0, blue: 0, opacity: environment.colorScheme == .dark ? 0 : Float(opacity))
    }
}
