import SwiftUI
import Synchronization

/// A complete design system: a palette for every appearance, type, and every other visual choice the kit's views
/// make: the material of each kind of surface, corners, borders, elevation, density, the sizes controls share, how
/// screens are laid out at each width, how controls fade and settle, motion, haptics, and how each kind of component
/// differs from the standard look.
///
/// Pick one of the built-in families (``Family``), each made from your ``Brand``, or make your own from the same
/// parts:
///
/// ```swift
/// let theme = Theme.glass(brand: Brand(accent: 0x6B4FD8))       // Liquid Glass on the floating layer
/// let flat = Theme.solid(brand: brand)                           // opaque everywhere, sharp corners
/// let own = Theme(brand: brand, surfaces: .outlined, density: .compact)
/// ```
///
/// A part you leave out is the glass family's: `own` above has glass's corners, borders, motion and the rest. Check a
/// theme of your own with ``verify(overrides:)`` in your tests; every built-in family passes it.
///
/// Make a theme once, keep it, and install it at the root of each scene with `.theme(_:)`. Views
/// below draw with it as ``ResolvedTheme``, with the accessibility settings where they're drawn applied:
///
/// ```swift
/// @main
/// struct ExampleApp: App {
///     private let theme = Theme.glass(brand: Brand(accent: 0x6B4FD8))
///
///     var body: some Scene {
///         WindowGroup {
///             ContentView().theme(theme)
///         }
///     }
/// }
///
/// struct Caption: View {
///     @Environment(\.resolvedTheme) private var theme
///
///     var body: some View {
///         Text("Updated just now").foregroundStyle(theme.palette.secondaryText)
///     }
/// }
/// ```
///
/// The kit's views apply the accessibility settings to the theme where they're drawn, so every family follows
/// Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color and Dynamic Type the same way.
/// Draw your own views with `\.resolvedTheme` too: a theme's ``motion``, ``spacing`` and ``borders`` are the values
/// as made, before any setting.
///
/// Generating the palettes takes a little work, so build a theme once (a `static let`, or `@State`) rather than in a
/// view's `body`. A theme keeps its palettes and its ``components`` behind shared references: copying and storing it
/// is cheap, and two themes with the same parts, the same type and the same colours in every appearance are equal, as
/// two themes made from equal brands are.
public struct Theme: Sendable, Equatable {
    private final class Storage: Sendable {
        let typography: Typography
        let palettes: AppearanceValues<Palette<SRGBColor>>
        let palette: Palette<Color>
        let bodyFont: Font
        let clearGlassTints: AppearanceValues<ToneValues<SRGBColor>>
        let clearGlassTint: ToneValues<Color>
        let raisedSurfaces: AppearanceValues<[SRGBColor]>
        let raisedSurface: [Color]
        let textContrast: ContrastRequirement
        /// Each hue's person colours in every appearance, worked out the first time a view asks for them, then kept.
        let personColors = Mutex<[Int: AppearanceValues<PersonColors>]>([:])

        init(typography: Typography, palettes: AppearanceValues<Palette<SRGBColor>>) {
            self.typography = typography
            self.palettes = palettes
            palette = Palette(adapting: palettes)
            textContrast = Storage.textContrast(of: palettes)
            bodyFont = typography.font(.body)
            let clearGlassTints = AppearanceValues { appearance in
                ToneValues { GlassSurface.clearTint(from: palettes[appearance][$0].fill, in: appearance) }
            }
            self.clearGlassTints = clearGlassTints
            clearGlassTint = ToneValues { tone in
                Color(AdaptiveColor(values: AppearanceValues { clearGlassTints[$0][tone] }))
            }
            let raisedSurfaces = AppearanceValues { appearance in
                Elevation.heights.map { level in
                    Storage.raisedSurface(level: level, in: palettes[appearance], appearance: appearance)
                }
            }
            self.raisedSurfaces = raisedSurfaces
            raisedSurface = Elevation.heights.map { level in
                Color(AdaptiveColor(values: AppearanceValues { raisedSurfaces[$0][level] }))
            }
        }

        /// AAA (7:1) where, in every appearance, every text colour reads at it on every surface, as palettes made for
        /// Increase Contrast do; else AA (4.5:1), which every palette meets.
        static func textContrast(of palettes: AppearanceValues<Palette<SRGBColor>>) -> ContrastRequirement {
            let readsEnhanced = Appearance.allCases.allSatisfy { appearance in
                let increased = Appearance(colorScheme: appearance.colorScheme, contrast: .increased)
                let failures = palettes[appearance].contrastFailures(in: increased)
                return !failures.contains { $0.requirement == .enhancedText }
            }
            return readsEnhanced ? .enhancedText : .text
        }

        /// The surface at `level`: the palette's surface in a light appearance, where height shows as a shadow; in a
        /// dark one, the surface moved towards the fill, which every text colour reads on, as far as the level
        /// lifts it.
        static func raisedSurface(level: Int, in palette: Palette<SRGBColor>, appearance: Appearance) -> SRGBColor {
            guard appearance.isDark else { return palette.surface }
            return palette.fill.composited(over: palette.surface, opacity: Elevation.raised.lift(level: level))
        }
    }

    private let storage: Storage

    /// The material of each kind of surface.
    public var surfaces: Surfaces
    /// How round shapes are.
    public var corners: Corners
    /// The edges around surfaces and controls.
    public var borders: Borders
    /// How raised surfaces show their height.
    public var elevation: Elevation
    /// How closely things are packed.
    public var density: Density
    /// The sizes controls share, at the regular density: ``density`` scales them where they're drawn.
    public var sizes: Sizes
    /// How screens are laid out at each width class: margins, gutters, columns, the widest readable line and the side
    /// column, at the regular density: ``density`` scales its spaces where they're drawn.
    public var layout: Layout
    /// How far controls fade and settle to show their state.
    public var opacities: Opacities
    /// How things move.
    public var motion: MotionStyle
    /// How strongly events are answered with haptics.
    public var haptics: Haptics
    /// How each kind of component looks where it differs from the theme's standard look: none by default.
    public var components: Components {
        get { sharedComponents.components }
        set { sharedComponents = SharedComponents(newValue) }
    }

    /// The theme's ``components``, behind one reference: copying the theme copies none of them, and the environment
    /// hands them down as they are where no part of the app overrides them.
    private(set) var sharedComponents: SharedComponents

    /// Creates a theme from `brand`, generating its palettes, with the parts you choose. Every part defaults to the
    /// glass family's, today's look.
    ///
    /// - Parameters:
    ///   - brand: The colours and type the palettes are generated from.
    ///   - surfaces: The material of each kind of surface.
    ///   - corners: How round shapes are.
    ///   - borders: The edges around surfaces and controls.
    ///   - elevation: How raised surfaces show their height.
    ///   - density: How closely things are packed.
    ///   - sizes: The sizes controls share, at the regular density.
    ///   - layout: How screens are laid out at each width class, at the regular density.
    ///   - opacities: How far controls fade and settle to show their state.
    ///   - motion: How things move.
    ///   - haptics: How strongly events are answered with haptics.
    ///   - components: How each kind of component looks where it differs from the theme's standard look.
    public init(
        brand: Brand = .standard,
        surfaces: Surfaces = .glass,
        corners: Corners = .rounded,
        borders: Borders = .standard,
        elevation: Elevation = .flat,
        density: Density = .regular,
        sizes: Sizes = .standard,
        layout: Layout = .standard,
        opacities: Opacities = .standard,
        motion: MotionStyle = .standard,
        haptics: Haptics = .standard,
        components: Components = Components()
    ) {
        self.init(
            storage: Storage(
                typography: brand.typography,
                palettes: AppearanceValues { PaletteGenerator.palette(for: brand, in: $0) }
            ),
            surfaces: surfaces,
            corners: corners,
            borders: borders,
            elevation: elevation,
            density: density,
            sizes: sizes,
            layout: layout,
            opacities: opacities,
            motion: motion,
            haptics: haptics,
            components: components
        )
    }

    /// Creates a theme from palettes made by hand: a designer's own colours, or a generated theme's with a role
    /// changed.
    ///
    /// The components read every role, so each colour must read where its role is used, as ``Palette`` describes.
    /// Check the theme in your tests:
    ///
    /// ```swift
    /// let generated = Theme(brand: brand)
    /// let theme = Theme(typography: brand.typography) { appearance in
    ///     var palette = generated.palette(for: appearance)
    ///     palette.groupedBackground = appearance.colorScheme == .dark ? 0x121214 : 0xF4F2EE
    ///     return palette
    /// }
    /// #expect(theme.verify().isEmpty)
    /// ```
    ///
    /// Every part left out is the glass family's.
    ///
    /// - Parameters:
    ///   - typography: The theme's type. The system font by default.
    ///   - surfaces: The material of each kind of surface.
    ///   - corners: How round shapes are.
    ///   - borders: The edges around surfaces and controls.
    ///   - elevation: How raised surfaces show their height.
    ///   - density: How closely things are packed.
    ///   - sizes: The sizes controls share, at the regular density.
    ///   - layout: How screens are laid out at each width class, at the regular density.
    ///   - opacities: How far controls fade and settle to show their state.
    ///   - motion: How things move.
    ///   - haptics: How strongly events are answered with haptics.
    ///   - components: How each kind of component looks where it differs from the theme's standard look.
    ///   - palette: The palette of an appearance. It's called once for each of the four.
    public init(
        typography: Typography = .standard,
        surfaces: Surfaces = .glass,
        corners: Corners = .rounded,
        borders: Borders = .standard,
        elevation: Elevation = .flat,
        density: Density = .regular,
        sizes: Sizes = .standard,
        layout: Layout = .standard,
        opacities: Opacities = .standard,
        motion: MotionStyle = .standard,
        haptics: Haptics = .standard,
        components: Components = Components(),
        palette: (Appearance) -> Palette<SRGBColor>
    ) {
        self.init(
            storage: Storage(typography: typography, palettes: AppearanceValues(palette)),
            surfaces: surfaces,
            corners: corners,
            borders: borders,
            elevation: elevation,
            density: density,
            sizes: sizes,
            layout: layout,
            opacities: opacities,
            motion: motion,
            haptics: haptics,
            components: components
        )
    }

    private init(
        storage: Storage,
        surfaces: Surfaces,
        corners: Corners,
        borders: Borders,
        elevation: Elevation,
        density: Density,
        sizes: Sizes,
        layout: Layout,
        opacities: Opacities,
        motion: MotionStyle,
        haptics: Haptics,
        components: Components
    ) {
        self.storage = storage
        self.surfaces = surfaces
        self.corners = corners
        self.borders = borders
        self.elevation = elevation
        self.density = density
        self.sizes = sizes
        self.layout = layout
        self.opacities = opacities
        self.motion = motion
        self.haptics = haptics
        sharedComponents = SharedComponents(components)
    }

    /// The colours to draw with. Each follows the appearance it is drawn in.
    public var palette: Palette<Color> {
        storage.palette
    }

    /// The theme's type.
    public var typography: Typography {
        storage.typography
    }

    /// The space between things at the theme's density, as made. To draw, use ``ResolvedTheme/spacing``, which
    /// loosens a compact density at accessibility text sizes.
    public var spacing: Spacing {
        density.spacing
    }

    /// The contrast the theme's text reads at in every appearance, before any setting: AAA (7:1) where its palettes
    /// are made for it, as the high-contrast family's are, else AA (4.5:1).
    var textContrast: ContrastRequirement {
        storage.textContrast
    }

    /// The body font, made once so the root hands down the same value every time.
    var bodyFont: Font {
        storage.bodyFont
    }

    /// The exact colours of one appearance, for contrast checks, tests and exporting the palette.
    public func palette(for appearance: Appearance) -> Palette<SRGBColor> {
        storage.palettes[appearance]
    }

    /// The tint of clear glass in `tone`, following the appearance it's drawn in: the tone's fill, deepened where
    /// white needs it.
    func clearGlassTint(_ tone: Tone) -> Color {
        storage.clearGlassTint[tone]
    }

    /// The tint of clear glass in `tone` in one appearance.
    func clearGlassTint(_ tone: Tone, in appearance: Appearance) -> SRGBColor {
        storage.clearGlassTints[appearance][tone]
    }

    /// The surface colour at elevation `level`, following the appearance it's drawn in.
    func raisedSurface(_ level: Int) -> Color {
        storage.raisedSurface[Elevation.clamped(level)]
    }

    /// The surface colour at elevation `level` in one appearance.
    func raisedSurface(_ level: Int, in appearance: Appearance) -> SRGBColor {
        storage.raisedSurfaces[appearance][Elevation.clamped(level)]
    }

    /// The contrast text reads at in `appearance`: AAA (7:1) with Increase Contrast, or where the theme's palettes
    /// are made for it, as the high-contrast family's are; else AA (4.5:1).
    func textContrast(in appearance: Appearance) -> ContrastRequirement {
        max(ContrastRequirement.text(in: appearance), textContrast)
    }

    /// A person's colours for `hue`, in whole degrees from 0 to 359, in every appearance, the foreground reading at
    /// the theme's text contrast: worked out the first time they're asked for in this theme, then kept, so a view's
    /// `body`, such as an avatar's, only looks them up.
    func personColors(hue: Int) -> AppearanceValues<PersonColors> {
        let hue = (hue % 360 + 360) % 360
        if let kept = storage.personColors.withLock({ $0[hue] }) {
            return kept
        }
        let made = AppearanceValues { personColors(hue: hue, in: $0) }
        storage.personColors.withLock { $0[hue] = made }
        return made
    }

    /// A person's colours for `hue` in one appearance.
    func personColors(hue: Int, in appearance: Appearance) -> PersonColors {
        PersonColors(hue: hue, appearance: appearance, reaching: textContrast(in: appearance))
    }

    /// The pairs of the palettes that read with less contrast than they need, in every appearance: the first of the
    /// checks ``verify(overrides:)`` makes, which is the one to call.
    func contrastFailures() -> [ContrastFailure] {
        Appearance.allCases.flatMap { appearance in
            palette(for: appearance).contrastFailures(in: appearance)
        }
    }

    /// Whether two themes are the same: the same parts, the same type, and the same colours in every appearance.
    public static func == (lhs: Theme, rhs: Theme) -> Bool {
        lhs.surfaces == rhs.surfaces
            && lhs.corners == rhs.corners
            && lhs.borders == rhs.borders
            && lhs.elevation == rhs.elevation
            && lhs.density == rhs.density
            && lhs.sizes == rhs.sizes
            && lhs.layout == rhs.layout
            && lhs.opacities == rhs.opacities
            && lhs.motion == rhs.motion
            && lhs.haptics == rhs.haptics
            && lhs.sharedComponents == rhs.sharedComponents
            && (lhs.storage === rhs.storage
                || (lhs.storage.typography == rhs.storage.typography && lhs.storage.palettes == rhs.storage.palettes))
    }
}
