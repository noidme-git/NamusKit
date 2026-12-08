import Foundation
@testable import NamusKitUI

/// Accents an app might pick: hues all round the colour wheel at several saturations and brightnesses, the greys,
/// black and white, and a few well-known brand colours.
enum AccentSweep {
    static let seeds: [SRGBColor] = {
        var seeds: [SRGBColor] = [
            0x000000, 0xFFFFFF, 0x808080, 0xF2F2F2, 0x1C1C1E,
            0x007AFF, 0x25D366, 0xFFEB3B, 0xFFD60A, 0x84CC16, 0x5B4BEB,
            0x00FF00, 0xFF0000, 0x0000FF, 0xFF00FF, 0x00FFFF,
        ]
        for hue in stride(from: 0.0, to: 360.0, by: 15.0) {
            for (saturation, brightness) in [(1.0, 1.0), (0.6, 0.9), (0.9, 0.45), (0.25, 0.8), (0.12, 0.98), (1.0, 0.2)] {
                seeds.append(hsb(hue, saturation, brightness))
            }
        }
        return seeds
    }()

    /// A colour from hue (degrees), saturation and brightness, as colour pickers give them.
    static func hsb(_ hue: Double, _ saturation: Double, _ brightness: Double) -> SRGBColor {
        let sector = hue / 60
        let chroma = brightness * saturation
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (red, green, blue): (Double, Double, Double) = switch Int(sector) % 6 {
        case 0: (chroma, x, 0)
        case 1: (x, chroma, 0)
        case 2: (0, chroma, x)
        case 3: (0, x, chroma)
        case 4: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        let lift = brightness - chroma
        func byte(_ value: Double) -> UInt8 {
            UInt8(((value + lift) * 255).rounded())
        }
        return SRGBColor(red: byte(red), green: byte(green), blue: byte(blue))
    }

    /// The angle between two hues, in radians, from 0 to π.
    static func hueDistance(_ first: Double, _ second: Double) -> Double {
        abs(atan2(sin(first - second), cos(first - second)))
    }
}
