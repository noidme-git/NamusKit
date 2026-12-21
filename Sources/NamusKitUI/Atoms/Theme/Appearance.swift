import SwiftUI

/// The conditions a palette is drawn in: light or dark, at standard or increased contrast.
///
/// A ``Theme`` generates one palette for each of the four appearances. Views never pick one themselves: the
/// colours in ``Theme/palette`` follow the appearance of the place they are drawn in.
public struct Appearance: Sendable, Hashable, CaseIterable, CustomStringConvertible {
    /// Light or dark.
    public var colorScheme: ColorScheme
    /// Standard, or increased when Increase Contrast is on.
    public var contrast: ColorSchemeContrast

    /// Creates an appearance.
    public init(colorScheme: ColorScheme, contrast: ColorSchemeContrast = .standard) {
        self.colorScheme = colorScheme
        self.contrast = contrast
    }

    /// Light, at standard contrast.
    public static let light = Appearance(colorScheme: .light)

    /// Dark, at standard contrast.
    public static let dark = Appearance(colorScheme: .dark)

    /// All four appearances: light and dark, each at standard and increased contrast.
    public static let allCases: [Appearance] = [
        .light,
        .dark,
        Appearance(colorScheme: .light, contrast: .increased),
        Appearance(colorScheme: .dark, contrast: .increased)
    ]

    /// The appearance in words, such as `dark, increased contrast`.
    public var description: String {
        (colorScheme == .dark ? "dark" : "light") + (contrast == .increased ? ", increased contrast" : "")
    }

    /// Whether this is a dark appearance.
    var isDark: Bool {
        colorScheme == .dark
    }

    /// Whether Increase Contrast is on.
    var isIncreasedContrast: Bool {
        contrast == .increased
    }

    /// The appearance a view is drawn in: its colour scheme, at increased contrast where Increase Contrast is on or a
    /// preview forces it on (``ForcedAccessibility``).
    init(_ environment: EnvironmentValues) {
        let isForced = environment.forcedAccessibility.contains(.increasesContrast)
        self.init(
            colorScheme: environment.colorScheme,
            contrast: isForced ? .increased : environment.colorSchemeContrast
        )
    }
}

/// One value for each of the four appearances.
struct AppearanceValues<Value> {
    var light: Value
    var dark: Value
    var lightIncreasedContrast: Value
    var darkIncreasedContrast: Value

    /// Makes the value for each appearance.
    init(_ make: (Appearance) -> Value) {
        light = make(.light)
        dark = make(.dark)
        lightIncreasedContrast = make(Appearance(colorScheme: .light, contrast: .increased))
        darkIncreasedContrast = make(Appearance(colorScheme: .dark, contrast: .increased))
    }

    /// The value for `appearance`.
    subscript(appearance: Appearance) -> Value {
        switch (appearance.isDark, appearance.isIncreasedContrast) {
        case (false, false): light
        case (true, false): dark
        case (false, true): lightIncreasedContrast
        case (true, true): darkIncreasedContrast
        }
    }
}

extension AppearanceValues: Sendable where Value: Sendable {}
extension AppearanceValues: Equatable where Value: Equatable {}
extension AppearanceValues: Hashable where Value: Hashable {}
