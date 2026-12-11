import SwiftUI

/// Values that change how chip groups lay out their chips: the space between chips on a line, and between lines.
/// ``ChipGroup`` draws with them; each chip takes its own look from ``ChipTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the group is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// InterestsPicker()
///     .componentTokens(\.chipGroup, ChipGroupTokens(spacing: 12))
/// ```
public struct ChipGroupTokens: Sendable, Hashable {
    /// The space between chips on a line, and between the title and the chips. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The space between lines of wrapped chips. Nil: the same as ``spacing``.
    public var lineSpacing: CGFloat?

    /// Creates chip group tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between chips on a line.
    ///   - lineSpacing: The space between lines of wrapped chips.
    public init(spacing: CGFloat? = nil, lineSpacing: CGFloat? = nil) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ChipGroupTokens) -> ChipGroupTokens {
        ChipGroupTokens(
            spacing: overrides.spacing ?? spacing,
            lineSpacing: overrides.lineSpacing ?? lineSpacing
        )
    }
}
