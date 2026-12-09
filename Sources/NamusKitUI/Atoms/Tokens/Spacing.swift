import CoreGraphics

/// The space between things: padding, stack spacing and insets, as a scale of eight steps.
///
/// A theme's density sets the scale, loosened at accessibility text sizes, so read it from the resolved theme
/// rather than using numbers:
///
/// ```swift
/// @Environment(\.resolvedTheme) private var theme
///
/// VStack(spacing: theme.spacing.small) { ... }
///     .padding(theme.spacing.large)
/// ```
///
/// At the regular density the scale is on a 4-point grid, from 2 to 48 points; compact and comfortable densities
/// shrink or grow it, on a 2-point grid.
public struct Spacing: Sendable, Hashable {
    /// 2 points at the regular density: between a title and the line under it.
    public let xxSmall: CGFloat
    /// 4 points at the regular density: between an icon and its label.
    public let xSmall: CGFloat
    /// 8 points at the regular density: between related items.
    public let small: CGFloat
    /// 12 points at the regular density: inside small controls, between a row's parts.
    public let medium: CGFloat
    /// 16 points at the regular density: a screen's margins, inside cards.
    public let large: CGFloat
    /// 24 points at the regular density: between groups.
    public let xLarge: CGFloat
    /// 32 points at the regular density: between sections.
    public let xxLarge: CGFloat
    /// 48 points at the regular density: around a screen's single focus, such as an empty state.
    public let xxxLarge: CGFloat

    /// The scale at the regular density.
    static let standard = Spacing([2, 4, 8, 12, 16, 24, 32, 48])

    /// A scale from its eight steps, smallest first.
    private init(_ steps: [CGFloat]) {
        xxSmall = steps[0]
        xSmall = steps[1]
        small = steps[2]
        medium = steps[3]
        large = steps[4]
        xLarge = steps[5]
        xxLarge = steps[6]
        xxxLarge = steps[7]
    }

    /// The whole scale, smallest first.
    var steps: [CGFloat] {
        [xxSmall, xSmall, small, medium, large, xLarge, xxLarge, xxxLarge]
    }

    /// This scale with each step multiplied by `factor`, on the 2-point grid.
    func scaled(by factor: CGFloat) -> Spacing {
        Spacing(steps.map { Self.onGrid($0 * factor) })
    }

    /// `value` rounded to the 2-point grid, and at least 2 points.
    static func onGrid(_ value: CGFloat) -> CGFloat {
        max(2, (value / 2).rounded() * 2)
    }
}
