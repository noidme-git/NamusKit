import SwiftUI

extension Theme {
    /// How closely a theme packs things: the space between them, the space inside controls, and the height of rows
    /// and fields, which never drops below ``HitArea/minimumSize``.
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

        /// The space inside a button or a chip of `size`, in whole points, so each size keeps more than the one
        /// below it at every density.
        func controlPadding(_ size: ControlSize) -> ControlPadding {
            let regular: ControlPadding = switch size {
            case .mini: ControlPadding(vertical: 4, horizontal: 8)
            case .small: ControlPadding(vertical: 6, horizontal: 12)
            case .regular: ControlPadding(vertical: 10, horizontal: 16)
            case .large: ControlPadding(vertical: 14, horizontal: 20)
            case .extraLarge: ControlPadding(vertical: 18, horizontal: 24)
            @unknown default: ControlPadding(vertical: 10, horizontal: 16)
            }
            return ControlPadding(
                vertical: (regular.vertical * scale).rounded(),
                horizontal: (regular.horizontal * scale).rounded()
            )
        }

        /// The diameter of an icon button of `size` before Dynamic Type, on the 2-point grid.
        func iconButtonDiameter(_ size: ControlSize) -> CGFloat {
            let regular: CGFloat = switch size {
            case .mini: 24
            case .small: 30
            case .regular: 36
            case .large: 44
            case .extraLarge: 52
            @unknown default: 36
            }
            return Spacing.onGrid(regular * scale)
        }

        /// The side of a small control of `size` that people pick or drag, such as a swatch or a slider's thumb, before
        /// Dynamic Type, on the 2-point grid: 28 points at the regular size and density, as the system slider's thumb.
        func controlSide(_ size: ControlSize) -> CGFloat {
            let regular: CGFloat = switch size {
            case .mini: 20
            case .small: 24
            case .regular: 28
            case .large: 34
            case .extraLarge: 40
            @unknown default: 28
            }
            return Spacing.onGrid(regular * scale)
        }

        /// The diameter of a ring of `size`, such as a ring gauge or a progress ring, before Dynamic Type, on the
        /// 2-point grid: 52 points at the regular size and density.
        func ringDiameter(_ size: ControlSize) -> CGFloat {
            let regular: CGFloat = switch size {
            case .mini: 32
            case .small: 40
            case .regular: 52
            case .large: 64
            case .extraLarge: 80
            @unknown default: 52
            }
            return Spacing.onGrid(regular * scale)
        }

        /// This density with `settings`: at accessibility text sizes, compact turns regular.
        func resolved(for settings: AccessibilityPreferences) -> Density {
            settings.usesAccessibilityTextSize && self == .compact ? .regular : self
        }
    }
}

/// The space inside a control, above and below its label and before and after it.
struct ControlPadding: Hashable {
    var vertical: CGFloat
    var horizontal: CGFloat
}
