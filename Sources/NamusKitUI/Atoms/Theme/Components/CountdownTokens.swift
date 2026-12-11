import SwiftUI

/// Values that change how countdowns look: the symbol before the time and the space after it. ``Countdown`` draws
/// with them; the time's colours are its phase's, from the palette.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// DealCard()
///     .componentTokens(\.countdown, CountdownTokens(systemImage: "clock"))
/// ```
public struct CountdownTokens: Sendable, Hashable {
    /// The SF Symbol before the time. Nil: a timer, "timer".
    public var systemImage: String?
    /// The space between the symbol and the time. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates countdown tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol before the time.
    ///   - spacing: The space between the symbol and the time.
    public init(systemImage: String? = nil, spacing: CGFloat? = nil) {
        self.systemImage = systemImage
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CountdownTokens) -> CountdownTokens {
        CountdownTokens(
            systemImage: overrides.systemImage ?? systemImage,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The symbol before the time.
    var resolvedSystemImage: String {
        systemImage ?? "timer"
    }

    /// The space between the symbol and the time in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }
}
