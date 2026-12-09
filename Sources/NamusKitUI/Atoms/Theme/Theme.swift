import NamusKitCore
import SwiftUI

/// A complete design system: a palette for every appearance, type, and every other visual choice the kit's views
/// make: the material of each kind of surface, corners, borders, elevation, density, motion and haptics.
///
/// Pick one of the built-in families, each made from your ``Brand``, or make your own from the same parts:
///
/// ```swift
/// let theme = Theme.glass(brand: Brand(accent: 0x6B4FD8))       // Liquid Glass on the floating layer
/// let flat = Theme.solid(brand: brand)                           // opaque everywhere, sharp corners
/// let own = Theme(brand: brand, surfaces: .outlined, density: .compact)
/// ```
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
/// view's `body`. A theme keeps its palettes behind a single reference: copying and storing it is cheap, and two
/// themes with the same parts, the same type and the same colours in every appearance are equal, as two themes made
/// from equal brands are.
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
                Elevation.levels.map { level in
                    Storage.raisedSurface(level: level, in: palettes[appearance], appearance: appearance)
                }
            }
            self.raisedSurfaces = raisedSurfaces
            raisedSurface = Elevation.levels.map { level in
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
    /// How things move.
    public var motion: MotionStyle
    /// How strongly events are answered with haptics.
    public var haptics: Haptics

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
    ///   - motion: How things move.
    ///   - haptics: How strongly events are answered with haptics.
    public init(
        brand: Brand = .standard,
        surfaces: Surfaces = .glass,
        corners: Corners = .rounded,
        borders: Borders = .standard,
        elevation: Elevation = .flat,
        density: Density = .regular,
        motion: MotionStyle = .standard,
        haptics: Haptics = .standard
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
            motion: motion,
            haptics: haptics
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
    /// #expect(theme.contrastFailures().isEmpty)
    /// ```
    ///
    /// - Parameters:
    ///   - typography: The theme's type. The system font by default.
    ///   - surfaces: The material of each kind of surface.
    ///   - corners: How round shapes are.
    ///   - borders: The edges around surfaces and controls.
    ///   - elevation: How raised surfaces show their height.
    ///   - density: How closely things are packed.
    ///   - motion: How things move.
    ///   - haptics: How strongly events are answered with haptics.
    ///   - palette: The palette of an appearance. It's called once for each of the four.
    public init(
        typography: Typography = .standard,
        surfaces: Surfaces = .glass,
        corners: Corners = .rounded,
        borders: Borders = .standard,
        elevation: Elevation = .flat,
        density: Density = .regular,
        motion: MotionStyle = .standard,
        haptics: Haptics = .standard,
        palette: (Appearance) -> Palette<SRGBColor>
    ) {
        self.init(
            storage: Storage(typography: typography, palettes: AppearanceValues(palette)),
            surfaces: surfaces,
            corners: corners,
            borders: borders,
            elevation: elevation,
            density: density,
            motion: motion,
            haptics: haptics
        )
    }

    private init(
        storage: Storage,
        surfaces: Surfaces,
        corners: Corners,
        borders: Borders,
        elevation: Elevation,
        density: Density,
        motion: MotionStyle,
        haptics: Haptics
    ) {
        self.storage = storage
        self.surfaces = surfaces
        self.corners = corners
        self.borders = borders
        self.elevation = elevation
        self.density = density
        self.motion = motion
        self.haptics = haptics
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

    /// The pairs that read with less contrast than they need, in every appearance.
    ///
    /// A theme generated from a brand has none; the check is here so an app's own tests can prove it, above all for
    /// palettes made by hand.
    public func contrastFailures() -> [ContrastFailure] {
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
            && lhs.motion == rhs.motion
            && lhs.haptics == rhs.haptics
            && (lhs.storage === rhs.storage
                || (lhs.storage.typography == rhs.storage.typography && lhs.storage.palettes == rhs.storage.palettes))
    }
}

// MARK: - The environment

extension EnvironmentValues {
    /// The theme installed above this view with `.theme(_:)`, as the app made it, or ``Theme/glass``.
    ///
    /// To draw, read ``resolvedTheme`` instead, which applies the accessibility settings here.
    public internal(set) var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.glass
}

extension View {
    /// Installs `theme` for this view and everything below it.
    ///
    /// Besides the theme itself, the modifier sets the tint to the accent's text colour, which reads on every
    /// surface, so links, toggles and the system's own controls take the theme's accent; it makes the theme's body
    /// font the default and its design the design of every system font below. Apply it once at the root of each
    /// scene, and again only where a part of the app wears another theme. The values it hands down are made once
    /// per theme, so a root that updates often doesn't make the views below it update.
    ///
    /// The tint is a text colour, so for a filled button use ``PrimaryButtonStyle``, which pairs the accent's fill
    /// with the content colour that reads on it, rather than a system style that puts white text on the tint.
    ///
    /// The theme writes to the log under "ui.theme", at notice, when it's installed and when it changes: its
    /// density, motion and haptics. Give the log outside this modifier, with `.log(_:)`, for these to be written.
    public func theme(_ theme: Theme) -> some View {
        modifier(ThemeModifier(theme: theme))
    }
}

private struct ThemeModifier: ViewModifier {
    let theme: Theme

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .environment(\.theme, theme)
            .tint(theme.palette.accent.text)
            .fontDesign(theme.typography.design)
            .font(theme.bodyFont)
            .onAppear {
                ThemeEvents(log: log).installed(theme)
            }
            .onChange(of: theme) { _, theme in
                ThemeEvents(log: log).changed(to: theme)
            }
    }
}

/// What `.theme(_:)` writes to the log, under "ui.theme": a theme installed where views appear, and changed.
///
/// The accessibility settings the theme follows are left out: they can tell a reader about a person's health.
struct ThemeEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.theme"

    /// Events written to `log`, under the theme's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// `theme` was installed where views appeared.
    func installed(_ theme: Theme) {
        log.notice(
            "installed density=\(name: theme.density) motion=\(name: theme.motion) haptics=\(name: theme.haptics)"
        )
    }

    /// The theme installed here changed to `theme`, such as when a person picked another one.
    func changed(to theme: Theme) {
        log.notice(
            "changed density=\(name: theme.density) motion=\(name: theme.motion) haptics=\(name: theme.haptics)"
        )
    }
}
