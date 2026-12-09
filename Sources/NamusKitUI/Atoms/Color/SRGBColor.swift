import Foundation
import SwiftUI

/// An opaque colour in the sRGB colour space, as three 8-bit components.
///
/// `SRGBColor` is the plain value that palettes are generated in and that contrast is measured on. Its components are
/// exactly what is drawn, so a contrast ratio computed from them is the ratio people see.
///
/// Write a colour as a hexadecimal literal:
///
/// ```swift
/// let accent: SRGBColor = 0x007AFF
/// let ratio = accent.contrastRatio(with: .white)   // 4.02
/// ```
public struct SRGBColor: Sendable, Hashable, CustomStringConvertible, ExpressibleByIntegerLiteral {
    /// The red component, from 0 to 255.
    public var red: UInt8
    /// The green component, from 0 to 255.
    public var green: UInt8
    /// The blue component, from 0 to 255.
    public var blue: UInt8

    /// Creates a colour from its red, green and blue components.
    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Creates a colour from a number written as `0xRRGGBB`.
    ///
    /// - Precondition: `hex` is at most `0xFFFFFF`. A number with an alpha byte is a programming error: check numbers
    ///   that arrive at run time with ``init(validatingHex:)``, and parse text with ``init(hexString:)``.
    public init(hex: UInt32) {
        precondition(hex <= 0xFFFFFF, "SRGBColor(hex:) takes 0xRRGGBB, without alpha")
        self.init(red: UInt8(hex >> 16 & 0xFF), green: UInt8(hex >> 8 & 0xFF), blue: UInt8(hex & 0xFF))
    }

    /// Creates a colour from a number written as `0xRRGGBB`, or returns `nil` if the number is larger, such as an
    /// `0xAARRGGBB` value with an alpha byte from a design tool. Use it for numbers that arrive at run time.
    public init?(validatingHex hex: UInt32) {
        guard hex <= 0xFFFFFF else {
            return nil
        }
        self.init(hex: hex)
    }

    /// Creates a colour from a hexadecimal literal written as `0xRRGGBB`.
    public init(integerLiteral value: UInt32) {
        self.init(hex: value)
    }

    /// Creates a colour from text such as `"#007AFF"` or `"007aff"`, or returns `nil` if the text isn't six
    /// hexadecimal digits with an optional leading `#`.
    public init?(hexString: String) {
        let digits = hexString.hasPrefix("#") ? hexString.dropFirst() : Substring(hexString)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        self.init(hex: value)
    }

    /// The colour as a number written `0xRRGGBB`.
    public var hex: UInt32 {
        UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue)
    }

    /// The colour as `#RRGGBB`.
    public var description: String {
        let digits = String(hex, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: 6 - digits.count) + digits
    }

    /// White, `#FFFFFF`.
    public static let white = SRGBColor(hex: 0xFFFFFF)

    /// Black, `#000000`.
    public static let black = SRGBColor(hex: 0x000000)
}

// MARK: - Contrast

extension SRGBColor {
    /// The colour's relative luminance as WCAG 2.2 defines it: 0 for black, 1 for white.
    public var relativeLuminance: Double {
        let linear = self.linear
        return 0.2126 * linear.red + 0.7152 * linear.green + 0.0722 * linear.blue
    }

    /// The WCAG 2.2 contrast ratio between this colour and `other`, from 1 (none) to 21 (black on white).
    ///
    /// The ratio is symmetric: which colour is the text and which is its background doesn't matter.
    public func contrastRatio(with other: SRGBColor) -> Double {
        let luminances = (relativeLuminance, other.relativeLuminance)
        return (max(luminances.0, luminances.1) + 0.05) / (min(luminances.0, luminances.1) + 0.05)
    }

    /// This colour drawn at `opacity` over an opaque `background`, as one opaque colour.
    ///
    /// Use it to measure text on a translucent fill: composite the fill over what's behind it, then measure.
    ///
    /// - Parameters:
    ///   - background: The opaque colour behind this one.
    ///   - opacity: From 0 (only the background shows) to 1 (only this colour shows). Values outside that range are
    ///     clamped.
    public func composited(over background: SRGBColor, opacity: Double) -> SRGBColor {
        let opacity = min(max(opacity, 0), 1)
        func mix(_ top: UInt8, _ bottom: UInt8) -> UInt8 {
            UInt8((Double(top) * opacity + Double(bottom) * (1 - opacity)).rounded())
        }
        return SRGBColor(
            red: mix(red, background.red),
            green: mix(green, background.green),
            blue: mix(blue, background.blue)
        )
    }

    /// This colour, made lighter or darker in its own hue until it meets `requirement` against every one of
    /// `backgrounds`.
    ///
    /// A colour that already meets the requirement is returned unchanged. Otherwise only its perceptual lightness
    /// moves (in OKLCH), to the nearest lightness that meets the requirement, lighter or darker, so the result still
    /// reads as the same hue. When some backgrounds are lighter than that lightness and some darker, it lies between
    /// them. If no lightness meets the requirement, the result is the one whose lowest contrast is highest.
    ///
    /// ```swift
    /// let name = SRGBColor(hex: 0xFFD60A).ensuringContrast(.text, against: [.white])   // a deep, readable yellow
    /// let tag = SRGBColor(hex: 0xFFD60A).ensuringContrast(.text, against: [.black, .white])   // a gold for both
    /// ```
    public func ensuringContrast(_ requirement: ContrastRequirement, against backgrounds: [SRGBColor]) -> SRGBColor {
        adjusted(toReach: requirement.minimumRatio, against: backgrounds)
    }

    /// This colour itself if it already reaches `ratio` against every background; otherwise the nearest lightness of
    /// its hue that does (see `OKLCH.adjusted(toReach:against:)`). Returning `self` keeps a colour that reads
    /// exactly as it was given, where a trip through OKLCH could round a channel by one.
    func adjusted(toReach ratio: Double, against backgrounds: [SRGBColor]) -> SRGBColor {
        reaches(ratio, against: backgrounds) ? self : OKLCH(self).adjusted(toReach: ratio, against: backgrounds)
    }

    /// Whether this colour reaches `ratio` against every one of `backgrounds`.
    func reaches(_ ratio: Double, against backgrounds: [SRGBColor]) -> Bool {
        backgrounds.allSatisfy { contrastRatio(with: $0) >= ratio }
    }

    /// The lowest of this colour's contrast ratios against `backgrounds`.
    func lowestContrast(against backgrounds: [SRGBColor]) -> Double {
        backgrounds.map(contrastRatio(with:)).min() ?? .infinity
    }

    /// The components with sRGB's transfer function removed.
    var linear: LinearRGB {
        LinearRGB(red: Self.linearize(red), green: Self.linearize(green), blue: Self.linearize(blue))
    }

    /// The colour as SwiftUI resolves colours: in sRGB, fully opaque.
    var resolved: Color.Resolved {
        Color.Resolved(colorSpace: .sRGB, red: Float(red) / 255, green: Float(green) / 255, blue: Float(blue) / 255)
    }

    /// The nearest colour to one SwiftUI resolved, as if opaque: components outside sRGB are kept inside it.
    init(_ resolved: Color.Resolved) {
        func component(_ value: Float) -> UInt8 {
            value.isNaN ? 0 : UInt8((min(max(value, 0), 1) * 255).rounded())
        }
        self.init(red: component(resolved.red), green: component(resolved.green), blue: component(resolved.blue))
    }

    private static func linearize(_ component: UInt8) -> Double {
        let value = Double(component) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}

/// A colour's sRGB components without the transfer function: proportional to light, from 0 to 1 inside the gamut.
struct LinearRGB: Hashable {
    var red: Double
    var green: Double
    var blue: Double

    /// Whether every component is inside 0...1, within `tolerance`.
    func isInGamut(tolerance: Double = 0.0001) -> Bool {
        [red, green, blue].allSatisfy { $0 >= -tolerance && $0 <= 1 + tolerance }
    }

    /// The nearest 8-bit sRGB colour: components clamped to 0...1, encoded and rounded.
    var srgb: SRGBColor {
        func encode(_ value: Double) -> UInt8 {
            let value = min(max(value, 0), 1)
            let gamma = value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
            return UInt8((gamma * 255).rounded())
        }
        return SRGBColor(red: encode(red), green: encode(green), blue: encode(blue))
    }
}

extension Color {
    /// A SwiftUI colour that draws `color` exactly, in sRGB, in every appearance.
    public init(_ color: SRGBColor) {
        self.init(.sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255)
    }
}
