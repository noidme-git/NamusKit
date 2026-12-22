/// What became of a notification handed to ``Notifier/schedule(_:id:trigger:)``: scheduled, changed by a mute on its
/// thread or on who it's about, or held back.
///
/// ```swift
/// let outcome = try await notifier.schedule(reminder, id: "standup", trigger: .after(.seconds(30 * 60)))
/// if outcome == .heldBack {
///     inbox.showInApp(reminder)
/// }
/// ```
public enum SchedulingOutcome: Sendable, Hashable, CaseIterable {
    /// Scheduled as given.
    case scheduled
    /// Scheduled to arrive quietly, without a sound and to the notification list only: its thread or who it's about is
    /// muted when it arrives, and the mute list's ``MutePolicy`` asked for quiet.
    case scheduledQuietly
    /// Not scheduled: its thread or who it's about is muted when it would arrive, and the mute list's ``MutePolicy``
    /// holds it back, or the app's data is being wiped. Schedule it again once the mute ends if it still matters.
    case heldBack
}

extension SchedulingOutcome {
    /// The outcome of a mute with `effect` on a notification that arrives while it lasts.
    init(_ effect: MutePolicy.Effect) {
        switch effect {
        case .deliver: self = .scheduled
        case .quiet: self = .scheduledQuietly
        case .holdBack: self = .heldBack
        }
    }
}
