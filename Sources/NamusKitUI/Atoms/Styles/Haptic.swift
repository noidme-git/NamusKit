import SwiftUI

extension View {
    /// Plays the theme's haptic for `event` each time `trigger` changes: what ``Theme/Haptics`` gives the event, or
    /// nothing when the theme's haptics are off. The system's own haptics setting always wins.
    ///
    /// The kit's selection controls, such as ``ChipToggleStyle``, play the selection haptic themselves. Buttons, as
    /// the system's do, play none: mark what an action did instead.
    ///
    /// ```swift
    /// Button("Add to List") { list.add(item) }
    ///     .haptic(.success, trigger: list.count)
    /// ```
    ///
    /// It draws nothing, so VoiceOver reads nothing of it, and it writes nothing to the log: the change that triggers
    /// it does. Don't make it the only sign that something happened: show it too, for people who don't feel it.
    ///
    /// - Made of: the system's sensory feedback, at the strength the theme gives the event.
    /// - Used by: ``ActionTile``, ``CardStack``, ``CartRow``, ``CelebrationOverlay``, ``ChipGroup``,
    ///   ``ChipToggleStyle``, ``BidPanel``, ``CopyableText``, ``CheckedField``, ``DeliveryCheck``, ``NumberPad``,
    ///   ``OptionSearchList``, ``PageIndicator``, ``PeoplePicker``,
    ///   ``MediaViewer``,
    ///   ``RailSplit``,
    ///   ``PollOptionRow``, ``ProductCard``, ``ProductGallery``, ``QuantityStepper``, ``RangeSlider``,
    ///   ``RatingPicker``, ``ReactionPicker``, ``RequestActionBar``, ``SelectionMarkToggleStyle``, ``SendButton``,
    ///   ``ShutterButton``, ``SignInTemplate``, ``StepFlowTemplate``, ``SuggestionChips``, ``SwatchPicker``,
    ///   ``SwipeActionBar``, ``SymbolToggleStyle``, ``VoiceClipPlayer``,
    ///   ``TabStrip``,
    ///   ``OutcomeTemplate`` as a success first shows,
    ///   `edgeSwipeAction(edge:systemImage:label:threshold:perform:)`, `holdAction(duration:progress:label:perform:)`,
    ///   `snapsToCorners(allowed:corner:)`, and an app's own controls.
    public func haptic(_ event: Theme.HapticEvent, trigger: some Equatable) -> some View {
        modifier(HapticModifier(event: event, trigger: trigger))
    }
}

extension View {
    /// Plays the theme's haptic for `event` when `trigger` changes and `condition` holds for its old and new values,
    /// such as only when a drag crosses its threshold, not when it falls back or ends.
    func haptic<Trigger: Equatable>(
        _ event: Theme.HapticEvent,
        trigger: Trigger,
        condition: @escaping (_ oldValue: Trigger, _ newValue: Trigger) -> Bool
    ) -> some View {
        modifier(HapticModifier(event: event, trigger: trigger, condition: condition))
    }
}

private struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let event: Theme.HapticEvent
    let trigger: Trigger
    var condition: (Trigger, Trigger) -> Bool = { _, _ in true }

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let feedback = theme.haptics.feedback(for: event)
        content.sensoryFeedback(trigger: trigger) { oldValue, newValue in
            condition(oldValue, newValue) ? feedback : nil
        }
    }
}
