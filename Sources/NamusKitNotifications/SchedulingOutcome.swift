/// What became of a notification handed to ``Notifier/schedule(_:id:trigger:)``: scheduled, or changed or held back by
/// a mute on its thread.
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
    /// Scheduled to arrive quietly, without a sound and to the notification list only: its thread is muted when it
    /// arrives, and the mute list's ``MutePolicy`` asked for quiet.
    case scheduledQuietly
    /// Not scheduled: its thread is muted when it would arrive, and the mute list's ``MutePolicy`` holds it back.
    /// Schedule it again once the mute ends if it still matters.
    case heldBack
}
