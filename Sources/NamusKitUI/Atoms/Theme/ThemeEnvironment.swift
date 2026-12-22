import NamusKitCore
import SwiftUI

extension EnvironmentValues {
    /// The theme installed above this view with `.theme(_:)`, as the app made it, or ``Theme/glass``.
    ///
    /// To draw, read ``resolvedTheme`` instead, which applies the accessibility settings here.
    public internal(set) var theme: Theme {
        get { self[ThemeKey.self] }
        set {
            self[ThemeKey.self] = newValue
            self[ThemeComponentsKey.self] = newValue.sharedComponents.overridden(by: self[ComponentOverridesKey.self])
        }
    }

    /// The component overrides of the part of the app a view is drawn in, nearest last; the theme's own come under
    /// them, merged with them as either is set (``themeComponents``).
    var componentOverrides: Theme.Components {
        get { self[ComponentOverridesKey.self].components }
        set {
            let overrides = SharedComponents(newValue)
            self[ComponentOverridesKey.self] = overrides
            self[ThemeComponentsKey.self] = theme.sharedComponents.overridden(by: overrides)
        }
    }

    /// The component tokens here: the theme's own with the overrides of the part of the app over them, merged where
    /// the theme or the overrides are set, so a view reading them merges nothing (``ResolvedTheme/components``).
    var themeComponents: SharedComponents {
        self[ThemeComponentsKey.self]
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.glass
}

private struct ComponentOverridesKey: EnvironmentKey {
    static let defaultValue = SharedComponents.none
}

private struct ThemeComponentsKey: EnvironmentKey {
    static let defaultValue = ThemeKey.defaultValue.sharedComponents
}

extension View {
    /// Installs `theme` for this view and everything below it.
    ///
    /// Besides the theme itself, the modifier sets the tint to the accent's text colour, which reads on every
    /// surface, so links, toggles, a tab bar's selected tab and the system's other controls take the theme's accent;
    /// it makes the theme's body font the default and its design the design of every system font below. Apply it once
    /// at the root of each scene, and again only where a part of the app wears another theme. The values it hands
    /// down are made once per theme, so a root that updates often doesn't make the views below it update.
    ///
    /// A `TabView` below it needs nothing more: its bar stays the system's own, with its selected tab in the tint and
    /// its badges in the system's colours.
    ///
    /// The tint is a text colour, so for a filled button use ``PrimaryButtonStyle``, which pairs the accent's fill
    /// with the content colour that reads on it, rather than a system style that puts white text on the tint.
    ///
    /// The theme writes to the log under "ui.theme", at notice, when it's installed and when it changes: its
    /// density, motion and haptics. Give the log outside this modifier, with `.log(_:)`, for these to be written.
    ///
    /// Don't apply it to each view, or to change one colour: install it once per scene, and make the change in the
    /// ``Theme``, so every view takes it.
    ///
    /// - Made of: the environment's theme, tint, font design and body font.
    /// - Used by: every kit view, through `\.resolvedTheme`.
    public func theme(_ theme: Theme) -> some View {
        modifier(ThemeModifier(theme: theme, isInstalled: true))
    }

    /// Draws this view in `theme`, as `theme(_:)` does, without installing it: for a sample of a theme people may
    /// choose, such as a theme picker's preview of each family, which changes no setting, so writes nothing to the log.
    func sampledTheme(_ theme: Theme) -> some View {
        modifier(ThemeModifier(theme: theme, isInstalled: false))
    }
}

private struct ThemeModifier: ViewModifier {
    let theme: Theme
    /// Whether the theme is installed, as an app's setting, which the log writes, or only drawn as a sample.
    let isInstalled: Bool

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .environment(\.theme, theme)
            .tint(theme.palette.accent.text)
            .fontDesign(theme.typography.design)
            .font(theme.bodyFont)
            .onAppear {
                guard isInstalled else { return }
                ThemeEvents(log: log).installed(theme)
            }
            .onChange(of: theme) { _, theme in
                guard isInstalled else { return }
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
