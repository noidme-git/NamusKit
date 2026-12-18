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
    /// - Used by: ``CartRow`` while a person chooses among an order's lines, and an app's inbox and message lists
    ///   while they select rows, to forward or delete several at once.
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
        let accessibility = SelectableRowLook.accessibility(isSelecting: isSelecting, isSelected: isSelected)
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
                .viewAccessibility(SelectableRowLook.target)
                .onTapGesture { isSelected.toggle() }
                .allowsHitTesting(isSelecting)
        }
        .viewAccessibility(accessibility) { (_: ActionSource) in isSelected.toggle() }
        .motion(.standard, value: isSelecting)
    }
}

/// What assistive technologies and touch get from a selectable row.
enum SelectableRowLook {
    /// The one target over the row, which takes the taps while its list selects: a part of the row, which VoiceOver
    /// skips since it reads the row, taking taps over at least ``HitArea/minimumSize``. It's the same while the list
    /// doesn't select, when it takes no taps at all.
    static let target = ViewAccessibility.controlPart

    /// While selecting, one element joining the row's words, read as a button, selected while it's ticked, that
    /// activating ticks or unticks; otherwise a group whose parts VoiceOver reads and acts on as before. Either way
    /// the row keeps its own words, and only the target over it takes taps.
    static func accessibility(isSelecting: Bool, isSelected: Bool) -> ViewAccessibility {
        guard isSelecting else { return ViewAccessibility(element: .container) }
        return ViewAccessibility(
            element: .combined,
            traits: isSelected ? [.isButton, .isSelected] : .isButton,
            activation: .init(ActionSource.accessibilityAction)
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
