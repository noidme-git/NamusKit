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
    /// Whether Button Shapes (Show Borders) is on.
    var showsButtonShapes = false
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
    /// The settings of the place a view is drawn: the system's, with any a preview or sample forces on
    /// (``ForcedAccessibility``).
    init(_ environment: EnvironmentValues) {
        let forced = environment.forcedAccessibility
        self.init(
            contrast: forced.contains(.increasesContrast) ? .increased : environment.colorSchemeContrast,
            reducesTransparency: environment.accessibilityReduceTransparency
                || forced.contains(.reducesTransparency),
            reducesMotion: environment.accessibilityReduceMotion || forced.contains(.reducesMotion),
            differentiatesWithoutColor: environment.accessibilityDifferentiateWithoutColor
                || forced.contains(.differentiatesWithoutColor),
            showsButtonShapes: environment.accessibilityShowBorders || forced.contains(.showsButtonShapes),
            dynamicTypeSize: environment.dynamicTypeSize
        )
    }
}

/// A theme as it applies where a view is drawn: the theme's choices with the accessibility settings there applied.
/// Read it to draw, so your views answer each setting as the kit's own do:
///
/// ```swift
/// struct Details: View {
///     @Environment(\.resolvedTheme) private var theme
///     @State private var isExpanded = false
///
///     var body: some View {
///         Button {
///             withAnimation(theme.motion.animation(.standard)) { isExpanded.toggle() }
///         } label: {
///             VStack(alignment: .leading, spacing: theme.spacing.small) { ... }
///                 .padding(theme.spacing.large)
///         }
///     }
/// }
/// ```
///
/// - Increase Contrast: the palette's increased-contrast colours (``palette`` follows it as it's drawn), at least a
///   thin edge on everything people act on, selection outlined, and clear glass turned regular.
/// - Reduce Transparency: glass and system materials turn solid.
/// - Reduce Motion: the ``Theme/MotionStyle/reduced`` motion, and views that come and go fade.
/// - Differentiate Without Color: selection and highlights outlined as well as coloured, and the states the kit's
///   views show by colour, such as a countdown ending soon or an invalid field, marked by a symbol too.
/// - Button Shapes (Show Borders): at least a thin edge on everything people act on, and the controls drawn without a
///   shape marked: an edge round a borderless icon button, a line under a text button's words.
/// - Dynamic Type: a compact density turns regular at accessibility sizes, and layouts stack.
///
/// The theme as the app made it, before any setting, is ``theme``, and `\.theme` in the environment.
public struct ResolvedTheme: Equatable, Sendable {
    /// The theme as the app made it, before any accessibility setting is applied.
    public let theme: Theme
    /// The settings it's resolved for.
    let settings: AccessibilityPreferences
    /// The theme's components with the overrides of the part of the app it's resolved in over them, merged where they
    /// were set: ``components``.
    private let sharedComponents: SharedComponents

    /// A theme resolved for `settings`, drawn with `components`: the theme's own with the overrides of the part of the
    /// app over them, merged where they were set, as the environment hands them down.
    init(theme: Theme, settings: AccessibilityPreferences, components: SharedComponents) {
        self.theme = theme
        self.settings = settings
        sharedComponents = components
    }

    /// A theme resolved for `settings`, in a part of the app with `overrides` over the theme's own components, or
    /// none.
    init(theme: Theme, settings: AccessibilityPreferences, overrides: Theme.Components? = nil) {
        let components = overrides.map { theme.sharedComponents.overridden(by: SharedComponents($0)) }
        self.init(theme: theme, settings: settings, components: components ?? theme.sharedComponents)
    }

    /// The colours to draw with. Each follows the appearance it's drawn in, Increase Contrast included.
    public var palette: Palette<Color> {
        theme.palette
    }

    /// The theme's type.
    public var typography: Typography {
        theme.typography
    }

    /// The theme's corners.
    public var corners: Theme.Corners {
        theme.corners
    }

    /// The theme's elevation.
    public var elevation: Theme.Elevation {
        theme.elevation
    }

    /// The component tokens here: the theme's ``Theme/components``, with the overrides of the part of the app it's
    /// drawn in over them, value by value, the nearest last. A nil value keeps the theme's standard one. They're
    /// merged where the theme and the overrides are set, so reading them merges nothing.
    public var components: Theme.Components {
        sharedComponents.components
    }

    /// The theme's haptics. The system's own setting is applied by the system.
    public var haptics: Theme.Haptics {
        theme.haptics
    }

    /// The theme's density, with a compact one loosened to regular at accessibility text sizes.
    public var density: Theme.Density {
        theme.density.resolved(for: settings)
    }

    /// The space between things at the resolved ``density``.
    public var spacing: Spacing {
        density.spacing
    }

    /// The sizes controls share, at the resolved ``density``: the theme's ``Theme/Sizes`` scaled, padding in whole
    /// points and sides and rings on the 2-point grid.
    public var sizes: Theme.Sizes {
        theme.sizes.scaled(for: density)
    }

    /// How screens are laid out here: the theme's ``Theme/Layout`` at the resolved ``density``, its margins and
    /// gutters scaled onto the 2-point grid. At accessibility text sizes lay out one column, as ``stacksContent``
    /// says, whatever the width: the kit's templates do.
    public var layout: Theme.Layout {
        theme.layout.scaled(for: density)
    }

    /// The theme's motion, ``Theme/MotionStyle/reduced`` while Reduce Motion is on.
    public var motion: Theme.MotionStyle {
        theme.motion.resolved(for: settings)
    }

    /// How far the theme fades and settles controls to show their state. Draw a press with
    /// ``pressedScale(isPressed:settles:)``, which applies Reduce Motion.
    public var opacities: Theme.Opacities {
        theme.opacities
    }

    /// How large a control is drawn: ``Theme/Opacities/pressedScale`` of its size while it's pressed, where it
    /// settles and the resolved ``motion`` settles pressed controls; else its own size, as with Reduce Motion.
    ///
    /// - Parameters:
    ///   - isPressed: Whether the control is pressed.
    ///   - settles: Whether the control settles when pressed; `false` for one that doesn't, such as one on Liquid
    ///     Glass, which answers a press itself.
    public func pressedScale(isPressed: Bool, settles: Bool = true) -> CGFloat {
        isPressed && settles && motion.settlesPressedControls ? opacities.pressedScale : 1
    }

    /// How something that waits pulses here, such as a placeholder while its content loads: at the resolved
    /// ``motion``'s pace, down to the theme's ``Theme/Opacities/pulseFloor``; nil where motion is reduced, which
    /// doesn't pulse.
    var pulse: Theme.MotionStyle.Pulse? {
        motion.pulsePeriod.map { Theme.MotionStyle.Pulse(period: $0, minimumOpacity: opacities.pulseFloor) }
    }

    /// The theme's edges, with Increase Contrast, Differentiate Without Color and Button Shapes applied: at least a
    /// thin edge on everything people act on, and selection outlined.
    public var borders: Theme.Borders {
        theme.borders.resolved(for: settings)
    }

    /// The contrast text reads at here: what text needs at the contrast here (``ContrastRequirement/text(at:)``), AAA
    /// (7:1) with Increase Contrast, or more where the theme's palettes are made for it, as the high-contrast family's
    /// are; else AA (4.5:1). Text the kit draws on what isn't the palette's, such as white over a picture, is made to
    /// read at it too.
    var textContrast: ContrastRequirement {
        max(ContrastRequirement.text(at: settings.contrast), theme.textContrast)
    }

    /// The colours of the person `seed` picks, such as a stable identifier: their quiet surface, such as an avatar's
    /// circle, and their colour on it, at the theme's text contrast, the same for the same seed everywhere and
    /// following the appearance they're drawn in.
    func personColors(seed: String) -> (background: Color, foreground: Color) {
        let colors = theme.personColors(hue: PersonColor.hue(for: seed))
        return (
            Color(AdaptiveColor(values: AppearanceValues { colors[$0].background })),
            Color(AdaptiveColor(values: AppearanceValues { colors[$0].foreground }))
        )
    }

    /// Whether layouts that sit side by side should stack, because text is at an accessibility size.
    public var stacksContent: Bool {
        settings.usesAccessibilityTextSize
    }

    /// The lines a short label, such as a chip's or a badge's, may take: one, so labels line up, or, at accessibility
    /// text sizes, as many as its words need, so none is cut short.
    var labelLineLimit: Int? {
        stacksContent ? nil : 1
    }

    /// Whether a state shown by colour should show another way too, because Differentiate Without Color is on. The
    /// theme's edges answer it themselves (``borders``); a view that marks a state with a symbol asks here.
    var differentiatesWithoutColor: Bool {
        settings.differentiatesWithoutColor
    }

    /// The exact colours of `colorScheme` at the contrast here, for a view that works out a colour of its own against
    /// one appearance's palette, such as a glyph on a colour the app chose. Draw with ``palette``, which follows the
    /// appearance by itself.
    func palette(for colorScheme: ColorScheme) -> Palette<SRGBColor> {
        theme.palette(for: Appearance(colorScheme: colorScheme, contrast: settings.contrast))
    }

    /// The material of `role`. With Reduce Transparency a system material turns solid; glass keeps its own path to
    /// solid, which keeps its tint (``GlassSurface``).
    func material(for role: SurfaceRole) -> Theme.SurfaceMaterial {
        resolved(theme.surfaces[role])
    }

    /// The material `request` is drawn in: the one its component's tokens give, or its role's, with Reduce
    /// Transparency applied to either alike, after any override.
    func material(for request: SurfaceRequest) -> Theme.SurfaceMaterial {
        resolved(request.material ?? theme.surfaces[request.role])
    }

    /// `material` with the settings here: a system material turns solid with Reduce Transparency.
    private func resolved(_ material: Theme.SurfaceMaterial) -> Theme.SurfaceMaterial {
        if settings.reducesTransparency, case .systemMaterial = material {
            return .solid(elevation: 0)
        }
        return material
    }

    /// Whether a surface in `role` is drawn as Liquid Glass here, rather than turned solid by Reduce Transparency.
    func drawsGlass(for role: SurfaceRole) -> Bool {
        guard case .glass(let glass) = material(for: role) else { return false }
        return glass.rendering(reduceTransparency: settings.reducesTransparency, contrast: settings.contrast) != .solid
    }
}

extension EnvironmentValues {
    /// The theme installed above this view, resolved for the accessibility settings here: what to draw with.
    ///
    /// The kit's views read the theme through it, so each setting is applied the same way everywhere; read it in your
    /// own views for the same reason. It's equal from one update to the next while neither the theme nor a setting
    /// changes, so reading it doesn't make a view draw again.
    public var resolvedTheme: ResolvedTheme {
        ResolvedTheme(theme: theme, settings: AccessibilityPreferences(self), components: themeComponents)
    }
}
