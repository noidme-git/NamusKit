import SwiftUI

/// One row people choose among others: a button holding a ``SelectionMark`` at its leading edge and the app's
/// content, with why it can't be chosen under it where it can't, and, where the list gives one, an accessory after the
/// button, such as an Edit button.
///
/// The kit's one selectable row: ``ChoiceGroup``, ``OptionSearchList`` and ``PeoplePicker`` draw each of their rows
/// with it. It draws no surface and writes nothing: the list around it does. Its content knows it's a row's
/// (`isChoiceRowContent`), so a view that would draw a card of its own, such as an ``AddressCard``, draws only what it
/// shows. The accessory sits outside the button: a tap on it is its own, never a choice, and VoiceOver reads it as
/// its own element after the row.
///
/// A row that can't be chosen is dimmed, all but its reason, which keeps the contrast of the secondary text role. A
/// chosen row shows its mark filled and VoiceOver hears it as selected, so being chosen never shows by colour alone.
/// A chosen row whose list opens content under it, in a ``ChoiceRowExpansion``, reads "Expanded" as well.
struct ChoiceRow<Content: View, Accessory: View>: View {
    private let isSelected: Bool
    private let style: SelectionMark.Style
    private let disabledReason: Text?
    private let isTakingTaps: Bool
    /// Whether the list shows content under the row, which it reads.
    private let isExpanded: Bool
    private let index: Int
    private let padding: CGFloat
    private let spacing: CGFloat
    private let choose: () -> Void
    private let content: Content
    /// What follows the row's button, outside it; nil for none.
    private let accessory: Accessory?

    /// A row at `index` in its list, chosen where `isSelected`, marked in `style`, that can't be chosen now where it
    /// has a `disabledReason`, and takes taps only where `isTakingTaps`: a tap, or VoiceOver's activation, runs
    /// `choose`. An `accessory`, where there is one, follows the button, outside it. Where `isExpanded`, the list
    /// shows content under the row, and VoiceOver hears so.
    init(
        isSelected: Bool,
        style: SelectionMark.Style,
        disabledReason: Text?,
        isTakingTaps: Bool,
        isExpanded: Bool = false,
        index: Int,
        padding: CGFloat,
        spacing: CGFloat,
        accessory: Accessory?,
        choose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.isSelected = isSelected
        self.style = style
        self.disabledReason = disabledReason
        self.isTakingTaps = isTakingTaps
        self.isExpanded = isExpanded
        self.index = index
        self.padding = padding
        self.spacing = spacing
        self.choose = choose
        self.content = content()
        self.accessory = accessory
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            button
            if let accessory {
                accessory
                    .padding(.trailing, padding)
            }
        }
    }

    /// The button that chooses the row: its mark, its content and its reason.
    private var button: some View {
        let dimming = disabledReason == nil ? 1 : theme.opacities.disabled
        return Button(action: choose) {
            HStack(spacing: spacing) {
                SelectionMark(isSelected: isSelected, style: style)
                    .opacity(dimming)
                VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                    content
                        .environment(\.isChoiceRowContent, true)
                        .opacity(dimming)
                    if let disabledReason {
                        disabledReason
                            .textRole(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(padding)
            .frame(minHeight: theme.density.minimumRowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .disabled(!isTakingTaps)
        .viewAccessibility(
            ChoiceRowLook.accessibility(
                isSelected: isSelected,
                index: index,
                isTakingTaps: isTakingTaps,
                isExpanded: isExpanded
            )
        ) { (_: Int) in
            choose()
        }
    }
}

extension ChoiceRow where Accessory == EmptyView {
    /// A row at `index` in its list, as the full initializer makes one, with nothing after its button.
    init(
        isSelected: Bool,
        style: SelectionMark.Style,
        disabledReason: Text?,
        isTakingTaps: Bool,
        index: Int,
        padding: CGFloat,
        spacing: CGFloat,
        choose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            isSelected: isSelected,
            style: style,
            disabledReason: disabledReason,
            isTakingTaps: isTakingTaps,
            index: index,
            padding: padding,
            spacing: spacing,
            accessory: nil,
            choose: choose,
            content: content
        )
    }
}

extension EnvironmentValues {
    /// Whether the views here are the content of a row people choose among others, such as a ``ChoiceGroup``'s: the
    /// row draws the card, takes the tap and reads as the button, so a view that would draw a card, a menu or actions
    /// of its own, such as an ``AddressCard``, draws only what it shows.
    @Entry var isChoiceRowContent = false
}

/// What VoiceOver hears of a row people choose, and when it takes taps.
enum ChoiceRowLook {
    /// Whether a row takes taps: one that can be chosen always does; one that can't only while it's chosen where
    /// several may be, so a person can clear it, though not choose it again. Where one is chosen, a tap on the chosen
    /// row changes nothing, so a disabled one takes none.
    static func isTakingTaps(isEnabled: Bool, isSelected: Bool, allowsMultiple: Bool) -> Bool {
        isEnabled || (allowsMultiple && isSelected)
    }

    /// One button, read by its content and its reason as a button reads its label: "Selected" while it's chosen,
    /// "Expanded" while its list shows content under it, as a disclosure's button reads, and, while it takes taps,
    /// activated by its `index`, so VoiceOver's double tap chooses it as a tap does.
    static func accessibility(
        isSelected: Bool,
        index: Int,
        isTakingTaps: Bool,
        isExpanded: Bool = false
    ) -> ViewAccessibility {
        ViewAccessibility(
            value: isExpanded ? .kit(DisclosureRowLook.expandedWords) : nil,
            traits: isSelected ? .isSelected : [],
            activation: isTakingTaps ? ViewAccessibility.ActionValue(index) : nil
        )
    }
}

/// What a chosen row opens under itself, such as the apps to pay from or a card's security code: the list's content,
/// outside the button that chooses the row, so its own controls take their own taps and VoiceOver reads them as their
/// own. It lines up with the row's content, past the mark, inside the row's padding, and takes the height it needs, so
/// its words wrap rather than being cut short.
///
/// - Used by: ``ChoiceGroup``.
struct ChoiceRowExpansion<Content: View>: View {
    private let style: SelectionMark.Style
    private let padding: CGFloat
    private let spacing: CGFloat
    private let content: Content

    /// The content under a row marked in `style`, with the row's `padding` around it and its `spacing` after the mark.
    init(style: SelectionMark.Style, padding: CGFloat, spacing: CGFloat, @ViewBuilder content: () -> Content) {
        self.style = style
        self.padding = padding
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            // Keeps the mark's room, as it grows with the text, so the content starts where the row's does.
            SelectionMark(isSelected: false, style: style)
                .hidden()
            content
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding([.horizontal, .bottom], padding)
    }
}
