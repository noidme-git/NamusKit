import SwiftUI

/// The colours of a design system, by role.
///
/// A palette comes in two forms. ``Theme/palette`` is a `Palette<Color>` whose colours follow the appearance they're
/// drawn in, so views simply use it. ``Theme/palette(for:)`` is a `Palette<SRGBColor>` with the exact colours of one
/// appearance, for contrast checks, tests and exporting the palette elsewhere.
///
/// Every colour whose name ends in `Text`, and each tone's ``ToneColors/text``, reads as text on every surface and
/// fill of its palette, and each tone's ``ToneColors/onFill`` reads on its ``ToneColors/fill``: at WCAG AA (4.5:1),
/// or AAA (7:1) when Increase Contrast is on. ``icon`` is for marks that aren't words and ``outline`` for the edges of
/// controls; both meet WCAG's minimum for them: 3:1, or 4.5:1 with Increase Contrast. ``contrastFailures(in:)`` lists
/// the pairs that don't, for palettes built by hand.
public struct Palette<Value> {
    /// The background of a plain screen.
    public var background: Value
    /// The background of a grouped screen, such as a form or settings.
    public var groupedBackground: Value
    /// Content raised above a background: grouped rows, cards, panels.
    public var surface: Value
    /// Content set apart on a plain background: a card, a well, an inset area.
    public var secondarySurface: Value
    /// A neutral fill for small controls: fields, chips, tracks, disabled buttons.
    public var fill: Value
    /// Hairlines between rows and around surfaces. Decorative, so it has no contrast requirement; the edge of a
    /// control is ``outline``.
    public var separator: Value
    /// The edge of a control that people need to see to find it, such as a text field at rest: at least 3:1 on every
    /// background, surface and fill (WCAG 1.4.11).
    public var outline: Value
    /// Titles and body text.
    public var primaryText: Value
    /// Subtitles, captions and details: at least 4.5:1 on every surface.
    public var secondaryText: Value
    /// Icons, chevrons and other marks that aren't words: at least 3:1 on every surface, WCAG's minimum for them.
    /// It doesn't read as text; the quietest text colour is ``secondaryText``.
    public var icon: Value
    /// The brand's accent.
    public var accent: ToneColors<Value>
    /// Success: saved, sent, connected.
    public var success: ToneColors<Value>
    /// Warnings.
    public var warning: ToneColors<Value>
    /// Failures and destructive actions.
    public var danger: ToneColors<Value>

    /// Creates a palette from its colours.
    public init(
        background: Value,
        groupedBackground: Value,
        surface: Value,
        secondarySurface: Value,
        fill: Value,
        separator: Value,
        outline: Value,
        primaryText: Value,
        secondaryText: Value,
        icon: Value,
        accent: ToneColors<Value>,
        success: ToneColors<Value>,
        warning: ToneColors<Value>,
        danger: ToneColors<Value>
    ) {
        self.background = background
        self.groupedBackground = groupedBackground
        self.surface = surface
        self.secondarySurface = secondarySurface
        self.fill = fill
        self.separator = separator
        self.outline = outline
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.icon = icon
        self.accent = accent
        self.success = success
        self.warning = warning
        self.danger = danger
    }

    /// The colours of `tone`.
    public subscript(tone: Tone) -> ToneColors<Value> {
        get {
            switch tone {
            case .accent: accent
            case .success: success
            case .warning: warning
            case .danger: danger
            }
        }
        set {
            switch tone {
            case .accent: accent = newValue
            case .success: success = newValue
            case .warning: warning = newValue
            case .danger: danger = newValue
            }
        }
    }

    /// The palette with each colour transformed, such as a `Palette<SRGBColor>` turned into hex strings.
    public func map<Result>(_ transform: (Value) -> Result) -> Palette<Result> {
        Palette<Result>(
            background: transform(background),
            groupedBackground: transform(groupedBackground),
            surface: transform(surface),
            secondarySurface: transform(secondarySurface),
            fill: transform(fill),
            separator: transform(separator),
            outline: transform(outline),
            primaryText: transform(primaryText),
            secondaryText: transform(secondaryText),
            icon: transform(icon),
            accent: accent.map(transform),
            success: success.map(transform),
            warning: warning.map(transform),
            danger: danger.map(transform)
        )
    }

    /// Pairs each colour with the same role's colour in `other`.
    func zip<Other>(_ other: Palette<Other>) -> Palette<(Value, Other)> {
        Palette<(Value, Other)>(
            background: (background, other.background),
            groupedBackground: (groupedBackground, other.groupedBackground),
            surface: (surface, other.surface),
            secondarySurface: (secondarySurface, other.secondarySurface),
            fill: (fill, other.fill),
            separator: (separator, other.separator),
            outline: (outline, other.outline),
            primaryText: (primaryText, other.primaryText),
            secondaryText: (secondaryText, other.secondaryText),
            icon: (icon, other.icon),
            accent: accent.zip(other.accent),
            success: success.zip(other.success),
            warning: warning.zip(other.warning),
            danger: danger.zip(other.danger)
        )
    }
}

extension Palette: Sendable where Value: Sendable {}
extension Palette: Equatable where Value: Equatable {}
extension Palette: Hashable where Value: Hashable {}
