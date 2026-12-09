import SwiftUI

extension View {
    /// Makes this row one target while its list selects rows, such as to forward or delete several messages: a
    /// ``SelectionMark`` comes in at its leading edge, and a tap anywhere on the row ticks it or unticks it.
    ///
    /// While the list selects, the row's own buttons and links don't act, so a tap meant to tick a row never opens
    /// it; the mark is the checkbox kind, filled in the accent while the row is ticked, so being ticked shows by shape
    /// as well as colour, and it comes and goes in the theme's motion, or fades where motion is reduced. The whole
    /// row takes the tap, over at least ``HitArea/minimumSize``. While the list doesn't select, the row is as it was,
    /// and only takes the space it did.
    ///
    /// ```swift
    /// ForEach($rows) { $row in
    ///     MessageRow(row.message)
    ///         .selectableRow(isSelecting: isSelecting, isSelected: $row.isTicked)
    /// }
    /// ```
    ///
    /// While the list selects, VoiceOver reads the row as one button, by its words, and says "selected" while it's
    /// ticked; activating it ticks or unticks it, and Voice Control and Full Keyboard Access act on it the same way.
    /// While it doesn't, VoiceOver reads the row's parts as before. It writes nothing to the log; the list writes how
    /// many rows are ticked.
    ///
    /// Don't use it in a `List` that already has an edit mode with its own selection; use the list's. Keep the
    /// row's own swipes and long presses for when it isn't selecting.
    ///
    /// - Made of: a ``SelectionMark`` of the checkbox kind, and one target over the row.
    /// - Used by: an app's inbox and message lists while they select rows, to forward or delete several at once.
    ///
    /// - Parameters:
    ///   - isSelecting: Whether the list is selecting rows.
    ///   - isSelected: Whether this row is ticked.
    public func selectableRow(isSelecting: Bool, isSelected: Binding<Bool>) -> some View {
        modifier(SelectableRowModifier(isSelecting: isSelecting, isSelected: isSelected))
    }
}

/// The mark, the one target over the row while selecting, and what VoiceOver reads.
private struct SelectableRowModifier: ViewModifier {
    let isSelecting: Bool
    @Binding var isSelected: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let element = SelectableRowLook.element(isSelecting: isSelecting, isSelected: isSelected)
        HStack(spacing: theme.spacing.medium) {
            if isSelecting {
                SelectionMark(isSelected: isSelected, style: .multiple)
                    .motionTransition(.move(edge: .leading).combined(with: .opacity))
            }
            content
                .allowsHitTesting(!isSelecting)
        }
        .overlay {
            // The one target while selecting; it takes no taps otherwise, so the row's own controls do.
            Color.clear
                .contentShape(Rectangle())
                .minimumHitArea(element.hitSide)
                .onTapGesture { isSelected.toggle() }
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: isSelecting ? .combine : .contain)
        .accessibleElement(element) { _ in isSelected.toggle() }
        .motion(.standard, value: isSelecting)
    }
}

/// What assistive technologies get from a selectable row.
enum SelectableRowLook {
    /// While selecting, a button, selected while it's ticked, that activating ticks or unticks, and that takes taps
    /// over the minimum area; otherwise nothing added to the row, whose own elements VoiceOver reads and acts on.
    static func element(isSelecting: Bool, isSelected: Bool) -> AccessibleElement<ActionSource> {
        guard isSelecting else { return AccessibleElement() }
        return AccessibleElement(
            traits: isSelected ? [.isButton, .isSelected] : .isButton,
            activation: .accessibilityAction,
            hitSide: HitArea.minimumSize
        )
    }
}

#Preview("Selectable row") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Text(verbatim: "Not selecting")
                .selectableRow(isSelecting: false, isSelected: .constant(false))
            Text(verbatim: "Ticked")
                .selectableRow(isSelecting: true, isSelected: .constant(true))
            Text(verbatim: "Not ticked")
                .selectableRow(isSelecting: true, isSelected: .constant(false))
        }
    }
}
