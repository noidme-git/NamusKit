import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Makes NamusKitUI themes from a project's theme files: one of the design system's families in the brand's colours
/// and type design.
///
/// A theme file holds only a brand. The theme the family makes from it checks its own contrast, and a brand whose
/// colours don't read in it falls back to the family's own colours, so a definition can't make words unreadable.
enum ThemeBuilder {
    /// The theme `definition` describes, and how many contrast problems made it fall back to the family's own
    /// colours; zero when the brand's are used.
    static func theme(for definition: ThemeDefinition) -> (theme: Theme, problems: Int) {
        let family = family(definition.family)
        guard let brand = brand(definition.brand) else { return (family.theme, 1) }
        let theme = family.theme(brand: brand)
        let problems = theme.verify().count
        return problems == 0 ? (theme, 0) : (family.theme, problems)
    }

    /// The NamusKitUI family of `family`.
    static func family(_ family: ThemeDefinition.Family) -> Theme.Family {
        switch family {
        case .glass: .glass
        case .solid: .solid
        case .elevated: .elevated
        case .outlined: .outlined
        case .immersive: .immersive
        case .highContrast: .highContrast
        }
    }

    /// The NamusKitUI brand of `brand`; nil when a colour isn't `#RRGGBB`.
    static func brand(_ brand: ThemeDefinition.Brand) -> Brand? {
        guard let accent = SRGBColor(hexString: brand.accent) else { return nil }
        let standard = Brand(accent: accent)
        func color(_ text: String?, _ fallback: SRGBColor) -> SRGBColor? {
            guard let text else { return fallback }
            return SRGBColor(hexString: text)
        }
        guard let success = color(brand.success, standard.success),
              let warning = color(brand.warning, standard.warning),
              let danger = color(brand.danger, standard.danger) else { return nil }
        let design: Font.Design = switch brand.typeDesign ?? .default {
        case .default: .default
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
        return Brand(
            accent: accent,
            success: success,
            warning: warning,
            danger: danger,
            tintsSurfaces: brand.tintsSurfaces,
            typography: Typography(design: design)
        )
    }
}
