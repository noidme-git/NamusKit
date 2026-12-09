import Foundation
@testable import NamusKitUI

/// Accents an app might pick: hues all round the colour wheel at several saturations and brightnesses, the greys,
/// black and white, and a few well-known brand colours.
enum AccentSweep {
    static let seeds: [SRGBColor] = {
        var seeds: [SRGBColor] = [
            0x000000, 0xFFFFFF, 0x808080, 0xF2F2F2, 0x1C1C1E,
            0x007AFF, 0x25D366, 0xFFEB3B, 0xFFD60A, 0x84CC16, 0x6B4FD8,
            0x00FF00, 0xFF0000, 0x0000FF, 0xFF00FF, 0x00FFFF
        ]
        for hue in stride(from: 0.0, to: 360.0, by: 15.0) {
            let shades = [(1.0, 1.0), (0.6, 0.9), (0.9, 0.45), (0.25, 0.8), (0.12, 0.98), (1.0, 0.2)]
            for (saturation, brightness) in shades {
                seeds.append(hsb(hue, saturation, brightness))
            }
        }
        return seeds
    }()

    /// A colour from hue (degrees), saturation and brightness, as colour pickers give them.
    static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> SRGBColor {
        let sector = hue / 60
        let chroma = brightness * saturation
        let middle = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        // Red, green and blue before lifting, by the sixth of the colour wheel the hue is in.
        let components: [Double] = switch Int(sector) % 6 {
        case 0: [chroma, middle, 0]
        case 1: [middle, chroma, 0]
        case 2: [0, chroma, middle]
        case 3: [0, middle, chroma]
        case 4: [middle, 0, chroma]
        default: [chroma, 0, middle]
        }
        let bytes = components.map { UInt8((($0 + brightness - chroma) * 255).rounded()) }
        return SRGBColor(red: bytes[0], green: bytes[1], blue: bytes[2])
    }

    /// The angle between two hues, in radians, from 0 to π.
    static func hueDistance(_ first: Double, _ second: Double) -> Double {
        abs(atan2(sin(first - second), cos(first - second)))
    }
}
