import SwiftUI

extension View {
    /// Plays the theme's haptic for `event` each time `trigger` changes: what ``Theme/Haptics`` gives the event, or
    /// nothing when the theme's haptics are off. The system's own haptics setting always wins.
    ///
    /// ```swift
    /// Toggle("Unread", isOn: $showsUnreadOnly)
    ///     .toggleStyle(.chip)
    ///     .haptic(.selection, trigger: showsUnreadOnly)
    /// ```
    public func haptic(_ event: Theme.Haptics.Event, trigger: some Equatable) -> some View {
        modifier(HapticModifier(event: event, trigger: trigger))
    }
}

private struct HapticModifier<Trigger: Equatable>: ViewModifier {
    let event: Theme.Haptics.Event
    let trigger: Trigger

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let feedback = theme.haptics.feedback(for: event)
        content.sensoryFeedback(trigger: trigger) { _, _ in feedback }
    }
}
