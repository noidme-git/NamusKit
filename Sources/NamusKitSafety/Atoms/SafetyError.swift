/// What the kit turns down: something asked of an SOS or of check-ins that can't be done as asked.
///
/// Failures to reach people are never thrown: an alert that doesn't go is tried again, and how each one is getting on
/// shows in its ``Incident``.
public enum SafetyError: Error, Equatable, Sendable, CaseIterable {
    /// There's no one to alert: the list of recipients is empty.
    case noRecipients
    /// A time that must be positive isn't: a grace period, early check-in window or one-off check-in below zero, a
    /// snooze or a check-in interval of zero or less.
    case invalidDuration
    /// A check-in schedule that never falls due, such as date components that name no part of a date.
    case invalidSchedule
    /// Check-ins aren't running, so there's nothing to snooze.
    case notRunning
    /// The missed check-in has gone to the recipients already, so it can't be snoozed or replaced by a new plan:
    /// check in first.
    case alreadyEscalated
    /// What the check-ins kept from before can't be read yet, as before the device's first unlock after a restart
    /// when their store is protected, so nothing may replace it: try again once ``CheckInTimer/reload()`` has read it.
    case storeUnavailable
    /// What the check-ins kept from before was written by a newer version of the kit, in a form this version doesn't
    /// read, as after the app went back to an older version. Nothing may replace it, as it may name a missed check-in
    /// the escalation scheduler holds, so this lasts until a version that reads it runs: ask the person to update the
    /// app.
    case storeFromNewerVersion
}
