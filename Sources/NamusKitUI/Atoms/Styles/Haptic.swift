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
    ///   ``FilterBar``'s quick chips,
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

/// Plays the theme's haptic for `event` when `trigger` changes and `condition` holds, and reports it as
/// ``AppliedHaptics``.
private struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let event: Theme.HapticEvent
    let trigger: Trigger
    var condition: (Trigger, Trigger) -> Bool = { _, _ in true }

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let feedback = theme.haptics.feedback(for: event)
        let applied = AppliedHaptics.Haptic(event: event, trigger: trigger, condition: condition)
        content
            .sensoryFeedback(trigger: trigger) { oldValue, newValue in
                condition(oldValue, newValue) ? feedback : nil
            }
            .transformPreference(AppliedHaptics.self) { $0.append(applied) }
    }
}

/// The haptics applied in a part of the view tree: each one's event and the value that plays it, inner views first.
///
/// Like ``AppliedAccessibility``, nothing in an app reads it, so it costs an app nothing. The tests draw a control as
/// an app does, draw it again once a person or the app has changed it, and read this off both drawings: so a control
/// whose haptic plays for a change the app makes, or no longer for a person's own, fails there.
package struct AppliedHaptics: PreferenceKey {
    /// One haptic, as a drawing applied it.
    package struct Haptic {
        /// The event the theme's haptic is played for.
        package let event: Theme.HapticEvent
        /// The value that plays it each time it changes.
        private let trigger: Any
        /// Whether it plays as a later drawing applies the given haptic in its place.
        private let playsAs: (Haptic) -> Bool

        /// The haptic for `event`, played each time `trigger` changes where `condition` holds for its old and new
        /// values.
        init<Trigger: Equatable>(
            event: Theme.HapticEvent,
            trigger: Trigger,
            condition: @escaping (Trigger, Trigger) -> Bool
        ) {
            self.event = event
            self.trigger = trigger
            playsAs = { next in
                guard let newValue = next.trigger as? Trigger else { return false }
                return newValue != trigger && condition(trigger, newValue)
            }
        }

        /// Whether it plays as a later drawing applies `next` in its place, as the system's sensory feedback plays:
        /// when the value that plays it has changed, and its condition holds for the old value and the new.
        package func plays(as next: Haptic) -> Bool {
            playsAs(next)
        }
    }

    package static var defaultValue: [Haptic] {
        []
    }

    package static func reduce(value: inout [Haptic], nextValue: () -> [Haptic]) {
        value += nextValue()
    }
}
