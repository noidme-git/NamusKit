import SwiftUI

/// A complete design system made from a ``Brand``: a palette for every appearance, and the brand's type.
///
/// Make a theme once, keep it, and install it at the root of each scene with `.theme(_:)`. Views
/// below read it from the environment:
///
/// ```swift
/// @main
/// struct ExampleApp: App {
///     private let theme = Theme(brand: Brand(accent: 0x5B4BEB))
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
/// view's `body`. A theme is a single reference to its generated palettes: copying, storing and comparing it is cheap,
/// and two themes made from equal brands are equal.
public struct Theme: Sendable, Equatable {
    private final class Storage: Sendable {
        let brand: Brand
        let palettes: AppearanceValues<Palette<SRGBColor>>
        let palette: Palette<Color>
        let bodyFont: Font

        init(brand: Brand) {
            self.brand = brand
            let palettes = AppearanceValues { PaletteGenerator.palette(for: brand, in: $0) }
            self.palettes = palettes
            palette = Palette(adapting: palettes)
            bodyFont = brand.typography.font(.body)
        }
    }

    private let storage: Storage

    /// Creates the theme of `brand`, generating its palettes.
    public init(brand: Brand = .standard) {
        storage = Storage(brand: brand)
    }

    /// The system's look: what views get when no theme is installed above them.
    public static let standard = Theme()

    /// The brand the theme is made from.
    public var brand: Brand {
        storage.brand
    }

    /// The colours to draw with. Each follows the appearance it is drawn in.
    public var palette: Palette<Color> {
        storage.palette
    }

    /// The brand's type.
    public var typography: Typography {
        storage.brand.typography
    }

    /// The brand's body font, made once so the root hands down the same value every time.
    var bodyFont: Font {
        storage.bodyFont
    }

    /// The exact colours of one appearance, for contrast checks, tests and exporting the palette.
    public func palette(for appearance: Appearance) -> Palette<SRGBColor> {
        storage.palettes[appearance]
    }

    /// The pairs that read with less contrast than they need, in every appearance.
    ///
    /// A theme generated from a brand has none; the check is here so an app's own tests can prove it.
    public func contrastFailures() -> [ContrastFailure] {
        Appearance.allCases.flatMap { appearance in
            palette(for: appearance).contrastFailures(at: appearance.contrast, appearance: appearance)
        }
    }

    /// Whether two themes are the same: made from equal brands.
    public static func == (lhs: Theme, rhs: Theme) -> Bool {
        lhs.storage === rhs.storage || lhs.storage.brand == rhs.storage.brand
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
    /// surface, so links, toggles and the system's own controls take the brand's colour; it makes the brand's body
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
