import SwiftUI

/// Values that change how code fields look: the space between their boxes. ``CodeField`` draws with them; each box is
/// drawn as a field is, on the theme's ``SurfaceRole/field`` surface.
///
/// Every value is optional: nil keeps the theme's own, worked out where the field is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// VerifyScreen()
///     .componentTokens(\.codeField, CodeFieldTokens(spacing: 12))
/// ```
public struct CodeFieldTokens: Sendable, Hashable {
    /// The space between two boxes. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates code field tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between two boxes.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CodeFieldTokens) -> CodeFieldTokens {
        CodeFieldTokens(spacing: overrides.spacing ?? spacing)
    }
}
