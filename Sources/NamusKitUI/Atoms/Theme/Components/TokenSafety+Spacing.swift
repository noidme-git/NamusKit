import CoreGraphics

extension TokenSafety {
    /// A component's spacing, padding or other length a token sets, where it's drawn: its token at the theme's
    /// density, to a whole point (``Theme/Density/length(_:on:)``), or `standard`, the theme's own, where the token is
    /// nil; never negative or not a number.
    ///
    /// - Parameters:
    ///   - token: The component's token, in points at the regular density; nil for the theme's.
    ///   - theme: The theme it's drawn in.
    ///   - standard: The theme's length for it, already at the theme's density.
    static func spacing(_ token: CGFloat?, in theme: ResolvedTheme, standard: CGFloat) -> CGFloat {
        token.map { theme.density.length($0, on: .wholePoint) } ?? length(standard)
    }
}
