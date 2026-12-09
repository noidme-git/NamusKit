import SwiftUI

/// Values that change how chips look: the space inside and between their parts, the type of their title, their shape,
/// their surface and its edge, and the tone a selected chip takes. ``Chip`` and ``ChipToggleStyle`` draw with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the chip is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them, as the theme's own sizes are.
///
/// ```swift
/// var components = Theme.Components()
/// components.chip = ChipTokens(shape: .roundedRectangle, selectedTone: .success)
///
/// FilterBar()
///     .componentTokens(\.chip, ChipTokens(padding: Theme.ControlPadding(vertical: 4, horizontal: 10)))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``, with these
/// tokens as its overrides for a part of the app). Whatever the values, a chip keeps the theme's edge for things
/// people act on, at least thin with Increase Contrast, its material turns solid with Reduce Transparency, and a chip
/// toggle takes taps over at least ``HitArea/minimumSize``.
public struct ChipTokens: Sendable, Hashable {
    /// The space inside the chip, around its title. Nil: the theme's padding for small controls
    /// (``Theme/Sizes/controlPadding(_:)`` at the small control size).
    public var padding: Theme.ControlPadding?
    /// The space between the chip's symbol, title and accessory. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The role whose weight the title takes from the theme's type. Nil: ``TextRole/tag``, medium.
    public var textRole: TextRole?
    /// The text style the title is sized by. Nil: the subheadline style.
    public var textStyle: Font.TextStyle?
    /// The chip's shape: a capsule, or a rectangle with the theme's small corners. Nil: the theme's shape for
    /// controls (``Theme/Corners/controls``).
    public var shape: Theme.ControlShape?
    /// The material the chip is drawn on, in place of the theme's for ``SurfaceRole/chip``. Nil: the theme's. Keep
    /// Liquid Glass off it: a chip sits on the content layer.
    public var material: Theme.SurfaceMaterial?
    /// The chip's edge at rest, in place of the theme's for ``SurfaceRole/chip``; never below the theme's edge for
    /// things people act on. Nil: the theme's.
    public var border: Theme.BorderWidth?
    /// The tone a selected chip is drawn in. Nil: the accent.
    public var selectedTone: Tone?

    /// Creates chip tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space inside the chip, around its title.
    ///   - spacing: The space between the chip's symbol, title and accessory.
    ///   - textRole: The role whose weight the title takes.
    ///   - textStyle: The text style the title is sized by.
    ///   - shape: The chip's shape.
    ///   - material: The material the chip is drawn on.
    ///   - border: The chip's edge at rest.
    ///   - selectedTone: The tone a selected chip is drawn in.
    public init(
        padding: Theme.ControlPadding? = nil,
        spacing: CGFloat? = nil,
        textRole: TextRole? = nil,
        textStyle: Font.TextStyle? = nil,
        shape: Theme.ControlShape? = nil,
        material: Theme.SurfaceMaterial? = nil,
        border: Theme.BorderWidth? = nil,
        selectedTone: Tone? = nil
    ) {
        self.padding = padding
        self.spacing = spacing
        self.textRole = textRole
        self.textStyle = textStyle
        self.shape = shape
        self.material = material
        self.border = border
        self.selectedTone = selectedTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ChipTokens) -> ChipTokens {
        ChipTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            textRole: overrides.textRole ?? textRole,
            textStyle: overrides.textStyle ?? textStyle,
            shape: overrides.shape ?? shape,
            material: overrides.material ?? material,
            border: overrides.border ?? border,
            selectedTone: overrides.selectedTone ?? selectedTone
        )
    }
}

extension ChipTokens {
    /// The surface a chip with these tokens asks for: its selected tone's while selected (the accent unless the
    /// tokens pick another), its `tone`'s, or the neutral chip, in the material and edge the tokens give, if any.
    /// Selection wins over a tone. A chip's tone marks a state, so with Differentiate Without Color it's outlined in
    /// its tone too, as selection is.
    ///
    /// - Parameters:
    ///   - isSelected: Whether the chip is selected.
    ///   - tone: The tone it's drawn in without being selected.
    ///   - isInteractive: Whether people act on the chip itself, as on a toggle.
    func request(isSelected: Bool, tone: Tone? = nil, isInteractive: Bool = false) -> SurfaceRequest {
        let tone = isSelected ? nil : tone
        return SurfaceRequest(
            role: .chip,
            tint: tone,
            isSelected: isSelected,
            selectedTone: selectedTone ?? .accent,
            tintMarksState: tone != nil,
            isInteractive: isInteractive,
            material: material,
            restingEdge: border
        )
    }
}

/// A chip's sizes, type and shape where it's drawn: its tokens over the theme's standard values, at the density
/// there, with the token floors applied last.
struct ChipMetrics: Hashable {
    /// The text style a chip's title is sized by, unless its tokens give another.
    static let standardTextStyle = Font.TextStyle.subheadline

    /// The space inside the chip, around its title.
    let padding: Theme.ControlPadding
    /// The space between its symbol, title and accessory.
    let spacing: CGFloat
    /// The look of its title and symbol: their size and weight, in the colour the surface gives them.
    let text: TextLook
    /// Its shape.
    let shape: SurfaceShape

    /// The metrics of a chip with `tokens` in `theme`.
    init(_ tokens: ChipTokens, in theme: ResolvedTheme) {
        let scale = theme.density.scale
        padding = TokenSafety.padding(
            (tokens.padding ?? theme.theme.sizes.controlPadding(.small)).scaled(by: scale)
        )
        spacing = TokenSafety.length(tokens.spacing.map { ($0 * scale).rounded() } ?? theme.spacing.xSmall)
        text = TextLook(
            tokens.textRole ?? .tag,
            textStyle: tokens.textStyle ?? Self.standardTextStyle,
            coloring: .inherited
        )
        shape = (tokens.shape ?? theme.corners.controls) == .capsule
            ? .capsule
            : .roundedRectangle(radius: theme.corners.small)
    }
}
