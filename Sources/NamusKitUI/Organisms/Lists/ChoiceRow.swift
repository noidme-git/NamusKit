import SwiftUI

/// One row people choose among others: a button holding a ``SelectionMark`` at its leading edge and the app's
/// content, with why it can't be chosen under it where it can't.
///
/// The kit's one selectable row: ``ChoiceGroup``, ``OptionSearchList`` and ``PeoplePicker`` draw each of their rows
/// with it. It draws no surface and writes nothing: the list around it does.
///
/// A row that can't be chosen is dimmed, all but its reason, which keeps the contrast of the secondary text role. A
/// chosen row shows its mark filled and VoiceOver hears it as selected, so being chosen never shows by colour alone.
struct ChoiceRow<Content: View>: View {
    private let isSelected: Bool
    private let style: SelectionMark.Style
    private let disabledReason: Text?
    private let isTakingTaps: Bool
    private let index: Int
    private let padding: CGFloat
    private let spacing: CGFloat
    private let choose: () -> Void
    private let content: Content

    /// A row at `index` in its list, chosen where `isSelected`, marked in `style`, that can't be chosen now where it
    /// has a `disabledReason`, and takes taps only where `isTakingTaps`: a tap, or VoiceOver's activation, runs
    /// `choose`.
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
        self.isSelected = isSelected
        self.style = style
        self.disabledReason = disabledReason
        self.isTakingTaps = isTakingTaps
        self.index = index
        self.padding = padding
        self.spacing = spacing
        self.choose = choose
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let dimming = disabledReason == nil ? 1 : theme.opacities.disabled
        Button(action: choose) {
            HStack(spacing: spacing) {
                SelectionMark(isSelected: isSelected, style: style)
                    .opacity(dimming)
                VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                    content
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
            ChoiceRowLook.accessibility(isSelected: isSelected, index: index, isTakingTaps: isTakingTaps)
        ) { (_: Int) in
            choose()
        }
    }
}

/// What VoiceOver hears of a row people choose, and when it takes taps.
enum ChoiceRowLook {
    /// Whether a row takes taps: one that can be chosen always does; one that can't only while it's chosen where
    /// several may be, so a person can clear it, though not choose it again. Where one is chosen, a tap on the chosen
    /// row changes nothing, so a disabled one takes none.
    static func isTakingTaps(isEnabled: Bool, isSelected: Bool, allowsMultiple: Bool) -> Bool {
        isEnabled || (allowsMultiple && isSelected)
    }

    /// One button, read by its content and its reason as a button reads its label: "Selected" while it's chosen, and,
    /// while it takes taps, activated by its `index`, so VoiceOver's double tap chooses it as a tap does.
    static func accessibility(isSelected: Bool, index: Int, isTakingTaps: Bool) -> ViewAccessibility {
        ViewAccessibility(
            traits: isSelected ? .isSelected : [],
            activation: isTakingTaps ? ViewAccessibility.ActionValue(index) : nil
        )
    }
}
