import SwiftUI

// An avatar's size is a value beneath the components that draw avatars: the component tokens that size an avatar
// (a call row's, a typing indicator's) sit below every component, so the size is declared here, with the values, and
// `Avatar` itself with the molecules. A nested type's namespace doesn't decide its level (docs/KITS.md).

extension Avatar {
    /// How large an avatar is: one of the sizes for where avatars usually sit, which follow the theme's density and
    /// grow with Dynamic Type up to half as large again, or a fixed diameter.
    ///
    /// ```swift
    /// Avatar(contact.name, size: .large)
    /// Avatar(contact.name, size: .custom(diameter: 72))
    /// ```
    public enum Size: Sendable, Hashable {
        /// 28 points at the regular density and text size: beside a line of text.
        case small
        /// 40 points: in a list row.
        case medium
        /// 56 points: in a prominent row or a card.
        case large
        /// 88 points: at the top of a profile.
        case extraLarge
        /// Exactly `diameter` points across, whatever the density and the text size: for a layout that fixes the
        /// circle, such as a photo-sized header. A negative diameter draws nothing.
        case custom(diameter: CGFloat)

        /// How far a named size grows with Dynamic Type: with the text, up to half as large again, so a row's avatar
        /// keeps room for its words.
        static let growth = DynamicTypeGrowth.halfAgain

        /// The circle's diameter at the regular density and text size.
        var standardDiameter: CGFloat {
            switch self {
            case .small: 28
            case .medium: 40
            case .large: 56
            case .extraLarge: 88
            case .custom(let diameter): max(diameter, 0)
            }
        }

        /// The named size this one draws as: itself, or for a custom diameter the named size nearest it, so what sits
        /// on an avatar, such as a presence dot, is sized by the four named sizes alone.
        var named: Size {
            guard case .custom(let diameter) = self else { return self }
            let named: [Size] = [.small, .medium, .large, .extraLarge]
            return named.min { abs($0.standardDiameter - diameter) < abs($1.standardDiameter - diameter) } ?? .medium
        }

        /// The circle's diameter at `density` while text is drawn at `textScale` times its default size: a named
        /// size scaled by the density onto the 2-point grid, then grown with the text up to ``growth``'s limit; a
        /// custom one as it is.
        func diameter(density: Theme.Density, textScale: CGFloat) -> CGFloat {
            if case .custom = self {
                return standardDiameter
            }
            return Self.growth.scaled(Spacing.onGrid(standardDiameter * density.scale), textScale: textScale)
        }
    }
}
