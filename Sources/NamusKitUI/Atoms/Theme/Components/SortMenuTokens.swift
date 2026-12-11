import SwiftUI

/// Values that change how sort menus look: the symbol before their title, and the role of their words.
/// ``SortMenu`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the menu is drawn.
///
/// ```swift
/// ResultsHeader()
///     .componentTokens(\.sortMenu, SortMenuTokens(systemImage: "line.3.horizontal.decrease"))
/// ```
public struct SortMenuTokens: Sendable, Hashable {
    /// The SF Symbol before the menu's words. Nil: "arrow.up.arrow.down".
    public var systemImage: String?
    /// The role the menu's words take. Nil: ``TextRole/label``.
    public var textRole: TextRole?

    /// Creates sort menu tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol before the menu's words.
    ///   - textRole: The role the menu's words take.
    public init(systemImage: String? = nil, textRole: TextRole? = nil) {
        self.systemImage = systemImage
        self.textRole = textRole
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SortMenuTokens) -> SortMenuTokens {
        SortMenuTokens(systemImage: overrides.systemImage ?? systemImage, textRole: overrides.textRole ?? textRole)
    }
}
