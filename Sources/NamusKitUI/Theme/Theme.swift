import SwiftUI

/// A complete design system: a palette for every appearance, and type. Make it from a ``Brand``, which works out the
/// palettes, or from palettes made by hand.
///
/// Make a theme once, keep it, and install it at the root of each scene with `.theme(_:)`. Views
/// below read it from the environment:
///
/// ```swift
/// @main
/// struct ExampleApp: App {
///     private let theme = Theme(brand: Brand(accent: 0x6B4FD8))
///
///     var body: some Scene {
///         WindowGroup {
///             ContentView().theme(theme)
///         }
///     }
/// }
///
/// struct Caption: View {
///     @Environment(\.theme) private var theme
///
///     var body: some View {
///         Text("Updated just now").foregroundStyle(theme.palette.secondaryText)
///     }
/// }
/// ```
///
/// Generating the palettes takes a little work, so build a theme once (a `static let`, or `@State`) rather than in a
/// view's `body`. A theme is a single reference to its palettes: copying and storing it is cheap, and two themes with
/// the same type and the same colours in every appearance are equal, as two themes made from equal brands are.
public struct Theme: Sendable, Equatable {
    private final class Storage: Sendable {
        let typography: Typography
        let palettes: AppearanceValues<Palette<SRGBColor>>
        let palette: Palette<Color>
        let bodyFont: Font
        let clearGlassTints: AppearanceValues<ToneValues<SRGBColor>>
        let clearGlassTint: ToneValues<Color>

        init(typography: Typography, palettes: AppearanceValues<Palette<SRGBColor>>) {
            self.typography = typography
            self.palettes = palettes
            palette = Palette(adapting: palettes)
            bodyFont = typography.font(.body)
            let clearGlassTints = AppearanceValues { appearance in
                ToneValues { GlassSurface.clearTint(from: palettes[appearance][$0].fill, in: appearance) }
            }
            self.clearGlassTints = clearGlassTints
            clearGlassTint = ToneValues { tone in
                Color(AdaptiveColor(values: AppearanceValues { clearGlassTints[$0][tone] }))
            }
        }
    }

    private let storage: Storage

    /// Creates the theme of `brand`, generating its palettes.
    public init(brand: Brand = .standard) {
        storage = Storage(
            typography: brand.typography,
            palettes: AppearanceValues { PaletteGenerator.palette(for: brand, in: $0) }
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
    ///   - palette: The palette of an appearance. It's called once for each of the four.
    public init(typography: Typography = .standard, palette: (Appearance) -> Palette<SRGBColor>) {
        storage = Storage(typography: typography, palettes: AppearanceValues(palette))
    }

    /// The system's look: what views get when no theme is installed above them.
    public static let standard = Theme()

    /// The colours to draw with. Each follows the appearance it is drawn in.
    public var palette: Palette<Color> {
        storage.palette
    }

    /// The theme's type.
    public var typography: Typography {
        storage.typography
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

    /// The pairs that read with less contrast than they need, in every appearance.
    ///
    /// A theme generated from a brand has none; the check is here so an app's own tests can prove it, above all for
    /// palettes made by hand.
    public func contrastFailures() -> [ContrastFailure] {
        Appearance.allCases.flatMap { appearance in
            palette(for: appearance).contrastFailures(in: appearance)
        }
    }

    /// Whether two themes are the same: the same type, and the same colours in every appearance.
    public static func == (lhs: Theme, rhs: Theme) -> Bool {
        lhs.storage === rhs.storage
            || (lhs.storage.typography == rhs.storage.typography && lhs.storage.palettes == rhs.storage.palettes)
    }
}

// MARK: - The environment

extension EnvironmentValues {
    /// The theme installed above this view with `.theme(_:)`, or ``Theme/standard``.
    public internal(set) var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.standard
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
    public func theme(_ theme: Theme) -> some View {
        modifier(ThemeModifier(theme: theme))
    }
}

private struct ThemeModifier: ViewModifier {
    let theme: Theme

    func body(content: Content) -> some View {
        content
            .environment(\.theme, theme)
            .tint(theme.palette.accent.text)
            .fontDesign(theme.typography.design)
            .font(theme.bodyFont)
    }
}
