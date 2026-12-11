import CoreGraphics

extension TokenSafety {
    /// A component's spacing where it's drawn: its token at the theme's density, in whole points, or `standard`, the
    /// theme's own spacing, where the token is nil; never negative or not a number.
    ///
    /// - Parameters:
    ///   - token: The component's spacing token, in points at the regular density; nil for the theme's.
    ///   - theme: The theme it's drawn in.
    ///   - standard: The theme's spacing for it, already at the theme's density.
    static func spacing(_ token: CGFloat?, in theme: ResolvedTheme, standard: CGFloat) -> CGFloat {
        length(token.map { ($0 * theme.density.scale).rounded() } ?? standard)
    }
}
