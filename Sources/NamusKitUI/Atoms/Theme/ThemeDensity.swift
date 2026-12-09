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
            Spacing.standard.scaled(by: scale)
        }

        /// How much this density scales the regular space.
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
            max(HitArea.minimumSize, (HitArea.minimumSize * scale).rounded())
        }

        /// This density with `settings`: at accessibility text sizes, compact turns regular.
        func resolved(for settings: AccessibilityPreferences) -> Density {
            settings.usesAccessibilityTextSize && self == .compact ? .regular : self
        }
    }
}
