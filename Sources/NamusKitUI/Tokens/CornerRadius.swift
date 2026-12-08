import CoreGraphics

/// Corner radii, from small controls to large panels.
///
/// Buttons, chips and badges are capsules and need no radius. For a shape inset inside another, such as a card's
/// image, use SwiftUI's `ConcentricRectangle`, which takes its corners from the shape it sits in.
public enum CornerRadius {
    /// 8 points: tags, small tiles, thumbnails.
    public static let small: CGFloat = 8
    /// 12 points: fields, banners, tiles.
    public static let medium: CGFloat = 12
    /// 20 points: cards and grouped sections.
    public static let large: CGFloat = 20
    /// 28 points: floating panels and sheets.
    public static let xLarge: CGFloat = 28

    /// The whole scale, smallest first.
    static let scale: [CGFloat] = [small, medium, large, xLarge]
}
