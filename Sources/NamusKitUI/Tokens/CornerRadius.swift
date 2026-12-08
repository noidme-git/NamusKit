import CoreGraphics

/// Corner radii, from small controls to large panels.
///
/// Buttons, chips and badges are capsules and need no radius. Nest shapes concentrically: a shape inset inside
/// another takes ``concentric(outer:inset:)``.
public enum CornerRadius {
    /// 8 points: tags, small tiles, thumbnails.
    public static let small: CGFloat = 8
    /// 12 points: fields, banners, tiles.
    public static let medium: CGFloat = 12
    /// 20 points: cards and grouped sections.
    public static let large: CGFloat = 20
    /// 28 points: floating panels and sheets.
    public static let xLarge: CGFloat = 28

    /// The radius of a shape inset `inset` points inside one with radius `outer`, so their corners share a centre.
    public static func concentric(outer: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outer - inset)
    }

    /// The whole scale, smallest first.
    static let scale: [CGFloat] = [small, medium, large, xLarge]
}
