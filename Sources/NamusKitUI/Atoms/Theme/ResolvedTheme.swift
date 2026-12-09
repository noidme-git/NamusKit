import SwiftUI

/// The accessibility settings a theme adapts to, read from the environment in one place. (Named apart from the
/// Accessibility framework's `AccessibilitySettings`.)
struct AccessibilityPreferences: Hashable, Sendable {
    /// Standard, or increased with Increase Contrast.
    var contrast: ColorSchemeContrast = .standard
    /// Whether Reduce Transparency is on.
    var reducesTransparency = false
    /// Whether Reduce Motion is on.
    var reducesMotion = false
    /// Whether Differentiate Without Color is on.
    var differentiatesWithoutColor = false
    /// The text size people chose.
    var dynamicTypeSize: DynamicTypeSize = .large

    /// Every setting at its default.
    static let standard = AccessibilityPreferences()

    /// Whether Increase Contrast is on.
    var increasesContrast: Bool {
        contrast == .increased
    }

    /// Whether text is at one of the accessibility sizes.
    var usesAccessibilityTextSize: Bool {
        dynamicTypeSize.isAccessibilitySize
    }
}

extension AccessibilityPreferences {
    /// The settings of the place a view is drawn.
    init(_ environment: EnvironmentValues) {
        self.init(
            contrast: environment.colorSchemeContrast,
            reducesTransparency: environment.accessibilityReduceTransparency,
            reducesMotion: environment.accessibilityReduceMotion,
            differentiatesWithoutColor: environment.accessibilityDifferentiateWithoutColor,
            dynamicTypeSize: environment.dynamicTypeSize
        )
    }
}

/// A theme as it applies where a view is drawn: the theme's choices with the accessibility settings there applied, so
/// no view resolves a setting itself.
///
/// - Increase Contrast: the palette's increased-contrast colours (``Theme/palette`` follows it as it's drawn), at
///   least a thin edge on everything people act on, selection outlined, and clear glass turned regular.
/// - Reduce Transparency: glass and system materials turn solid.
/// - Reduce Motion: the ``Theme/MotionStyle/reduced`` motion, and views that come and go fade.
/// - Differentiate Without Color: selection outlined as well as coloured.
/// - Dynamic Type: a compact density turns regular at accessibility sizes, and layouts stack.
struct ResolvedTheme: Equatable {
    /// The theme as the app made it.
    let theme: Theme
    /// The settings it's resolved for.
    let settings: AccessibilityPreferences

    /// The colours to draw with, following the appearance they're drawn in.
    var palette: Palette<Color> {
        theme.palette
    }

    /// The theme's type.
    var typography: Typography {
        theme.typography
    }

    /// The theme's corners.
    var corners: Theme.Corners {
        theme.corners
    }

    /// The theme's elevation.
    var elevation: Theme.Elevation {
        theme.elevation
    }

    /// The theme's haptics. The system's own setting is applied by the system.
    var haptics: Theme.Haptics {
        theme.haptics
    }

    /// The theme's density, loosened at accessibility text sizes.
    var density: Theme.Density {
        theme.density.resolved(for: settings)
    }

    /// The space between things at the resolved density.
    var spacing: Spacing {
        density.spacing
    }

    /// The theme's motion, reduced while Reduce Motion is on.
    var motion: Theme.MotionStyle {
        theme.motion.resolved(for: settings)
    }

    /// The theme's edges, with Increase Contrast and Differentiate Without Color applied.
    var borders: Theme.Borders {
        theme.borders.resolved(for: settings)
    }

    /// Whether layouts that sit side by side should stack, because text is at an accessibility size.
    var stacksContent: Bool {
        settings.usesAccessibilityTextSize
    }

    /// The material of `role`. With Reduce Transparency a system material turns solid; glass keeps its own path to
    /// solid, which keeps its tint (``GlassSurface``).
    func material(for role: SurfaceRole) -> Theme.SurfaceMaterial {
        let material = theme.surfaces[role]
        if settings.reducesTransparency, case .systemMaterial = material {
            return .solid(elevation: 0)
        }
        return material
    }
}

extension EnvironmentValues {
    /// The theme installed above this view, resolved for the accessibility settings here. The kit's views read the
    /// theme through it, so each setting is applied the same way everywhere.
    var resolvedTheme: ResolvedTheme {
        ResolvedTheme(theme: theme, settings: AccessibilityPreferences(self))
    }
}
