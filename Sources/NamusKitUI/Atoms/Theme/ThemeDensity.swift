import SwiftUI

extension Theme {
    /// How closely a theme packs things: the space between them, the space inside controls and the size of the
    /// controls themselves (``Theme/Sizes``), and the height of rows and fields, which never drops below
    /// ``HitArea/minimumSize``.
    ///
    /// Lists that people scan quickly suit ``compact``; long reading and older readers suit ``comfortable``. At
    /// accessibility text sizes a compact theme draws at the regular density, so the larger text has room.
    public enum Density: Sendable, Hashable, CaseIterable {
        /// Three quarters of the regular space.
        case compact
        /// The regular space.
        case regular
        /// A quarter more than the regular space.
        case comfortable

        /// The space between things at this density.
        public var spacing: Spacing {
            Spacing.standard.scaled(for: self)
        }

        /// How much this density scales the regular space. Draw lengths with ``length(_:on:)`` and ``padding(_:)``,
        /// which round what it scales; only they multiply by it.
        var scale: CGFloat {
            switch self {
            case .compact: 0.75
            case .regular: 1
            case .comfortable: 1.25
            }
        }

        /// The least height of a row or a field: the platform's minimum tap area, grown with the density but never
        /// shrunk.
        var minimumRowHeight: CGFloat {
            max(HitArea.minimumSize, length(HitArea.minimumSize, on: .wholePoint))
        }

        /// `length`, in points at the regular density, at this density and rounded on `grid`: the one place the kit
        /// scales a length by the density. A length below zero, or not a number, is none.
        func length(_ length: CGFloat, on grid: Grid) -> CGFloat {
            grid.rounded(TokenSafety.length(length) * scale)
        }

        /// `padding`, in points at the regular density, at this density: each side to a whole point, as
        /// ``length(_:on:)`` scales it.
        func padding(_ padding: ControlPadding) -> ControlPadding {
            ControlPadding(
                vertical: length(padding.vertical, on: .wholePoint),
                horizontal: length(padding.horizontal, on: .wholePoint)
            )
        }

        /// This density with `settings`: at accessibility text sizes, compact turns regular.
        func resolved(for settings: AccessibilityPreferences) -> Density {
            settings.usesAccessibilityTextSize && self == .compact ? .regular : self
        }
    }
}

extension Theme.Density {
    /// The grid a length at a density is rounded to. The sides of controls and marks, their diameters and rings go on
    /// the 2-point grid, so what's drawn round their centre stays on whole points; padding, the space between things
    /// and other lengths, such as a row's, a strip's or a picture's, go to a whole point.
    enum Grid: Sendable, CaseIterable {
        /// A whole point.
        case wholePoint
        /// The 2-point grid, never under 2 points.
        case twoPoint

        /// `length` rounded on this grid.
        func rounded(_ length: CGFloat) -> CGFloat {
            switch self {
            case .wholePoint: length.rounded()
            case .twoPoint: max(2, (length / 2).rounded() * 2)
            }
        }
    }
}
