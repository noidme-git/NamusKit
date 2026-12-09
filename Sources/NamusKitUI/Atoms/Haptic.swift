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
    /// - Used by: ``ChipToggleStyle``, ``SymbolToggleStyle``, and an app's own controls.
    public func haptic(_ event: Theme.HapticEvent, trigger: some Equatable) -> some View {
        modifier(HapticModifier(event: event, trigger: trigger))
    }
}

private struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let event: Theme.HapticEvent
    let trigger: Trigger

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let feedback = theme.haptics.feedback(for: event)
        content.sensoryFeedback(trigger: trigger) { _, _ in feedback }
    }
}
