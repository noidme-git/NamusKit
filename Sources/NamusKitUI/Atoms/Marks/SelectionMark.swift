import SwiftUI

/// The mark beside a choice: a radio button for one choice among several, or a checkbox for choices that can be
/// combined.
///
/// Selected, the mark is filled (a dot in its ring, or a check in its box) in the accent's colour; unselected, it's
/// the empty ring or box in the palette's outline colour, which people can see at 3:1, so selection shows by shape as
/// well as colour. Mixed, for a mark over several choices while only some of them are chosen, such as "Select all"
/// over a list, it's a dash in the filled ring or box, so it differs from both by shape too. Disabled, as
/// `.disabled(true)` makes it, it's drawn in the palette's secondary text colour, the kit's colour for what's out of
/// use, as on its disabled buttons. It changes in the theme's quick motion, and fades where motion is reduced.
///
/// ```swift
/// HStack {
///     SelectionMark(isSelected: method == .card)
///     Text("Card")
/// }
/// .accessibilityElement(children: .combine)
/// .accessibilityAddTraits(method == .card ? [.isButton, .isSelected] : .isButton)
///
/// SelectionMark(isSelected: filters.contains(.freeDelivery), style: .multiple)
/// SelectionMark(.mixed, style: .multiple)
/// ```
///
/// VoiceOver skips it: give the row it marks the `.isSelected` trait while it's selected. It writes nothing to the
/// log; the row people tap writes the choice.
///
/// Don't use it as a control by itself: put it in the row people tap, a `Button`, which takes the tap and carries the
/// selected trait.
///
/// - Made of: an ``Icon`` of its state's symbol, in the accent's or the palette's outline colour.
/// - Used by: ``SelectionMarkToggleStyle``, `selectableRow(isSelecting:isSelected:)`, ``CartRow`` in the cart,
///   ``ChoiceGroup``,
///   ``MediaGrid``'s tiles while it selects,
///   ``OptionSearchList``, ``PeoplePicker``, ``PollOptionRow``, ``ThemePicker``'s samples, and an app's rows that
///   people choose.
public struct SelectionMark: View {
    /// Whether a mark is for one choice or several.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// One choice among several: a radio button, a ring with a dot in it while selected.
        case single
        /// Choices that can be combined: a checkbox, a box with a check in it while selected.
        case multiple
    }

    /// What a mark shows of the choices it marks.
    public enum Selection: Sendable, Hashable, CaseIterable {
        /// Not chosen: the empty ring or box.
        case unselected
        /// Chosen: a dot in the ring, or a check in the box.
        case selected
        /// Some of the choices it stands for chosen and some not, such as "Select all" over a list where only some
        /// are chosen: a dash in the filled ring or box.
        case mixed
    }

    private let selection: Selection
    private let style: Style

    /// Creates a mark that's selected or not.
    ///
    /// - Parameters:
    ///   - isSelected: Whether the choice it marks is selected.
    ///   - style: A radio button for one choice, or a checkbox for several.
    public init(isSelected: Bool, style: Style = .single) {
        self.init(Selection(isSelected: isSelected), style: style)
    }

    /// Creates a mark that shows `selection`, such as a mixed checkbox over a list where only some are chosen.
    ///
    /// - Parameters:
    ///   - selection: Whether the choices it marks are chosen, not chosen, or mixed.
    ///   - style: A radio button for one choice, or a checkbox for several.
    public init(_ selection: Selection, style: Style = .single) {
        self.selection = selection
        self.style = style
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    /// The mark.
    public var body: some View {
        Icon(
            systemImage: SelectionMarkLook.symbol(style, selection: selection),
            coloring: .inherited,
            textStyle: .body
        )
            .foregroundStyle(
                SelectionMarkLook.color(isSelected: selection.isFilled, isEnabled: isEnabled, in: theme.palette)
            )
            .imageScale(.large)
            .motionSymbolSwap()
            .animation(theme.motion.animation(.quick), value: selection)
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the row it marks is read as selected.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// What a selection mark draws, from any palette: the view reads it from a `Palette<Color>`, and the tests check it
/// on a `Palette<SRGBColor>`.
enum SelectionMarkLook {
    /// The SF Symbol of a mark in `style`, selected or not (``symbol(_:selection:)``).
    static func symbol(_ style: SelectionMark.Style, isSelected: Bool) -> String {
        symbol(style, selection: SelectionMark.Selection(isSelected: isSelected))
    }

    /// The SF Symbol of a mark in `style` showing `selection`: a ring, a ring with a dot in it, or a dash in a filled
    /// ring, for one choice; a box, a box with a check in it, or a dash in a filled box, for several.
    static func symbol(_ style: SelectionMark.Style, selection: SelectionMark.Selection) -> String {
        switch (style, selection) {
        case (.single, .unselected): "circle"
        case (.single, .selected): "largecircle.fill.circle"
        case (.single, .mixed): "minus.circle.fill"
        case (.multiple, .unselected): "square"
        case (.multiple, .selected): "checkmark.square.fill"
        case (.multiple, .mixed): "minus.square.fill"
        }
    }

    /// The colour of a mark: the accent's text colour while selected and the outline's while not, both of which
    /// people can see on every surface; while disabled, the secondary text colour that the kit's disabled controls
    /// take, which still reads on every surface.
    static func color<Value>(isSelected: Bool, isEnabled: Bool, in palette: Palette<Value>) -> Value {
        guard isEnabled else { return SurfaceContent.disabled.text(in: palette) }
        return isSelected ? palette.accent.text : palette.outline
    }
}

#Preview("Selection mark") {
    ThemesPreview {
        SelectionMark(isSelected: false)
        SelectionMark(isSelected: true)
        SelectionMark(isSelected: false, style: .multiple)
        SelectionMark(isSelected: true, style: .multiple)
        SelectionMark(.mixed, style: .multiple)
        SelectionMark(isSelected: true).disabled(true)
    }
}

extension SelectionMark.Selection {
    /// The selection of a mark that's either selected or not.
    init(isSelected: Bool) {
        self = isSelected ? .selected : .unselected
    }

    /// Whether the mark is filled, as it is while selected or mixed, so it's drawn in the accent.
    var isFilled: Bool {
        self != .unselected
    }
}
