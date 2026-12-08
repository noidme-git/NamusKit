import CoreGraphics

/// The space between things, on a 4-point grid: padding, stack spacing and insets.
///
/// ```swift
/// VStack(spacing: Spacing.small) { ... }
///     .padding(Spacing.large)
/// ```
///
/// Components keep their own fine measurements; the scale is for the space between them.
public enum Spacing {
    /// 2 points: between a title and the line under it.
    public static let xxSmall: CGFloat = 2
    /// 4 points: between an icon and its label.
    public static let xSmall: CGFloat = 4
    /// 8 points: between related items.
    public static let small: CGFloat = 8
    /// 12 points: inside small controls, between a row's parts.
    public static let medium: CGFloat = 12
    /// 16 points: a screen's margins, inside cards.
    public static let large: CGFloat = 16
    /// 24 points: between groups.
    public static let xLarge: CGFloat = 24
    /// 32 points: between sections.
    public static let xxLarge: CGFloat = 32
    /// 48 points: around a screen's single focus, such as an empty state.
    public static let xxxLarge: CGFloat = 48

    /// The whole scale, smallest first.
    static let scale: [CGFloat] = [xxSmall, xSmall, small, medium, large, xLarge, xxLarge, xxxLarge]
}
