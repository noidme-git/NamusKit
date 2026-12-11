import SwiftUI

extension TokenSafety {
    /// A component's length where it's drawn in `theme`: the token's, in points at the regular density, scaled by the
    /// density there and rounded to a whole point; or, without one, `standard`, which is already the theme's. Never
    /// below zero.
    static func densityLength(_ token: CGFloat?, otherwise standard: CGFloat, in theme: ResolvedTheme) -> CGFloat {
        length(token.map { ($0 * theme.density.scale).rounded() } ?? standard)
    }
}
