import SwiftUI

/// Values that change how address cards look: the space inside them, between their lines and around their menu, and
/// the tones of their badges and of a note that the address can't be used. ``AddressCard`` draws with them, on the
/// theme's ``SurfaceRole/card`` surface.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// AddressList()
///     .componentTokens(\.addressCard, AddressCardTokens(padding: 12))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct AddressCardTokens: Sendable, Hashable {
    /// The space between the card's edge and what's on it. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the card's lines. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?
    /// The tone of the badges that name the address and mark it as the default. Nil: the accent.
    public var badgeTone: Tone?
    /// The tone of the note under an address that can't be used here. Nil: the warning.
    public var noteTone: Tone?
    /// The space between the card's top trailing corner and its edit menu. Nil: the theme's extra-small space.
    public var menuInset: CGFloat?

    /// Creates address card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space between the card's edge and what's on it.
    ///   - spacing: The space between the card's lines.
    ///   - badgeTone: The tone of the badges that name the address and mark it as the default.
    ///   - noteTone: The tone of the note under an address that can't be used here.
    ///   - menuInset: The space between the card's top trailing corner and its edit menu.
    public init(
        padding: CGFloat? = nil,
        spacing: CGFloat? = nil,
        badgeTone: Tone? = nil,
        noteTone: Tone? = nil,
        menuInset: CGFloat? = nil
    ) {
        self.padding = padding
        self.spacing = spacing
        self.badgeTone = badgeTone
        self.noteTone = noteTone
        self.menuInset = menuInset
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AddressCardTokens) -> AddressCardTokens {
        AddressCardTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            badgeTone: overrides.badgeTone ?? badgeTone,
            noteTone: overrides.noteTone ?? noteTone,
            menuInset: overrides.menuInset ?? menuInset
        )
    }
}
