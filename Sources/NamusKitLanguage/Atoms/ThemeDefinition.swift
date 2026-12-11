/// A theme, `themes/<id>.namus.json`: one of the design system's families, made from a brand.
///
/// This is the only place a definition holds a colour, and it holds only the brand's: every other look comes from
/// the theme the renderer builds, which checks its own contrast.
public struct ThemeDefinition: Hashable, Sendable {
    /// The design system's families.
    public enum Family: String, Hashable, Sendable, CaseIterable {
        /// Liquid Glass on the floating layer, solid content.
        case glass
        /// Solid surfaces.
        case solid
        /// Raised surfaces with shadows.
        case elevated
        /// Surfaces drawn with outlines.
        case outlined
        /// Content edge to edge, controls over it.
        case immersive
        /// The highest contrast.
        case highContrast
    }

    /// The type design a brand uses.
    public enum TypeDesign: String, Hashable, Sendable, CaseIterable {
        /// The system's default design.
        case `default`
        /// Rounded.
        case rounded
        /// Serif.
        case serif
        /// Monospaced.
        case monospaced
    }

    /// A brand: its colours, as `#RRGGBB`, and its type design.
    public struct Brand: Hashable, Sendable {
        /// The accent colour.
        public let accent: String
        /// The colour of success; nil for the family's.
        public let success: String?
        /// The colour of warnings; nil for the family's.
        public let warning: String?
        /// The colour of danger; nil for the family's.
        public let danger: String?
        /// Whether surfaces take a tint of the accent.
        public let tintsSurfaces: Bool
        /// The type design; nil for the default.
        public let typeDesign: TypeDesign?
    }

    /// The format the theme is written in.
    public let version: FormatVersion
    /// The theme's identifier, its file name.
    public let id: Identifier
    /// The family.
    public let family: Family
    /// The brand.
    public let brand: Brand
    /// Per-component token overrides, by component and token.
    public let componentTokens: [Identifier: [Identifier: Literal]]
}
