import SwiftUI

extension Theme {
    /// What a theme draws for a surface role: Liquid Glass, an opaque surface of the palette or in one of its tones,
    /// one of the system's materials, or nothing at all.
    public enum SurfaceMaterial: Sendable, Hashable {
        /// Liquid Glass. Apple keeps it to the layer that floats over content: bars, floating controls, menus and
        /// controls over media. It turns solid with Reduce Transparency, and clear glass turns regular with Increase
        /// Contrast.
        case glass(GlassSurface)
        /// An opaque surface of the palette, raised to `elevation`, from 0 (flat) to 4, as the theme's
        /// ``Theme/Elevation`` draws heights.
        case solid(elevation: Int)
        /// An opaque surface in `tone`, as a surface tinted in a tone draws it: the tone's quiet surface on the content
        /// layer, its fill on the floating layer, with the tone's own colour for what's on it. It has no height. The
        /// built-in families draw the outgoing bubble in the accent this way, so the person's own messages read apart
        /// from the other side's.
        case tinted(Tone)
        /// One of the system's standard materials: a blur that gives content depth, where Apple keeps Liquid Glass
        /// out. It turns solid with Reduce Transparency.
        case systemMaterial(MaterialThickness)
        /// No fill: what's behind shows through, and the role's border, if the theme draws one, marks the edge.
        case clear
    }

    /// How thick a system material is: thicker reads better, thinner shows more of what's behind.
    public enum MaterialThickness: Sendable, Hashable, CaseIterable {
        /// The most translucent.
        case ultraThin
        /// More translucent than regular.
        case thin
        /// The system's default.
        case regular
        /// More opaque than regular.
        case thick
        /// The most opaque.
        case ultraThick

        /// The system's material of this thickness.
        var material: Material {
            switch self {
            case .ultraThin: .ultraThinMaterial
            case .thin: .thinMaterial
            case .regular: .regularMaterial
            case .thick: .thickMaterial
            case .ultraThick: .ultraThickMaterial
            }
        }
    }

    /// The material a theme draws for each surface role.
    ///
    /// Start from one of the built-in families and change the roles you want:
    ///
    /// ```swift
    /// var surfaces = Theme.Surfaces.glass
    /// surfaces[.card] = .solid(elevation: 1)
    /// let theme = Theme(brand: brand, surfaces: surfaces, elevation: .raised)
    /// ```
    public struct Surfaces: Sendable, Hashable {
        private var materials: RoleValues<SurfaceMaterial>

        /// Creates surfaces from the material of each role.
        public init(_ material: (SurfaceRole) -> SurfaceMaterial) {
            materials = RoleValues(material)
        }

        /// The material of `role`.
        public subscript(role: SurfaceRole) -> SurfaceMaterial {
            get { materials[role] }
            set { materials[role] = newValue }
        }

        /// Liquid Glass on the floating layer, and solid content, as Apple's guidelines ask: regular glass on bars,
        /// floating controls and menus, clear glass over media, and opaque cards, fields, chips, sheets and bubbles,
        /// the outgoing bubble in the accent.
        public static let glass = Surfaces { role in
            switch role {
            case .bar, .floatingControl, .menu: .glass(.regular)
            case .overlayOnMedia: .glass(.clear)
            case .outgoingBubble: .tinted(.accent)
            case .background, .card, .field, .chip, .sheet, .incomingBubble: .solid(elevation: 0)
            }
        }

        /// Opaque surfaces everywhere, with no blur and no height, and the outgoing bubble in the accent.
        public static let solid = Surfaces { role in
            role == .outgoingBubble ? .tinted(.accent) : .solid(elevation: 0)
        }

        /// Opaque surfaces raised to a height by role: cards and incoming bubbles 1, bars 2, floating controls,
        /// sheets and controls over media 3, menus 4; the outgoing bubble in the accent. Pair them with
        /// ``Theme/Elevation/raised`` to show the heights.
        public static let elevated = Surfaces { role in
            switch role {
            case .background, .field, .chip: .solid(elevation: 0)
            case .card, .incomingBubble: .solid(elevation: 1)
            case .bar: .solid(elevation: 2)
            case .floatingControl, .sheet, .overlayOnMedia: .solid(elevation: 3)
            case .menu: .solid(elevation: 4)
            case .outgoingBubble: .tinted(.accent)
            }
        }

        /// No fill on cards, fields, chips and bubbles, whose borders mark their edges; opaque bars, floating
        /// controls, sheets and menus.
        public static let outlined = Surfaces { role in
            switch role {
            case .card, .field, .chip, .outgoingBubble, .incomingBubble: .clear
            case .background, .bar, .floatingControl, .sheet, .menu, .overlayOnMedia: .solid(elevation: 0)
            }
        }

        /// Opaque surfaces everywhere, as Reduce Transparency draws them, and the outgoing bubble in the accent.
        public static let highContrast = Surfaces { role in
            role == .outgoingBubble ? .tinted(.accent) : .solid(elevation: 0)
        }
    }
}
