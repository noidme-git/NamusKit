import Foundation
import NamusKitNotifications

extension CheckInTimer {
    /// The notifications that ask the person to check in, scheduled ahead of time so they show while the app isn't
    /// running.
    ///
    /// Give them a category whose actions check in and snooze, and route those actions to ``CheckInTimer/checkIn()``
    /// and ``CheckInTimer/snooze(for:)``. Keep the actions' default, which needs the device unlocked, so whoever holds
    /// a locked phone can't say the person is safe.
    public struct Prompts: Sendable {
        /// Where the prompts are scheduled.
        public var reminders: ReminderSchedule
        /// Shown when a check-in falls due.
        public var due: NotificationContent
        /// Shown a little before a missed check-in goes to the recipients, as a last chance; nil for none.
        public var warning: NotificationContent?
        /// How long before a missed check-in goes the warning shows; it never shows before the check-in falls due.
        public var warningLead: Duration

        /// Creates prompts.
        ///
        /// - Parameters:
        ///   - reminders: Where the prompts are scheduled.
        ///   - due: Shown when a check-in falls due.
        ///   - warning: Shown a little before a missed check-in goes; nil for none.
        ///   - warningLead: How long before it goes the warning shows; 5 minutes by default.
        public init(
            reminders: ReminderSchedule,
            due: NotificationContent,
            warning: NotificationContent? = nil,
            warningLead: Duration = .seconds(5 * 60)
        ) {
            self.reminders = reminders
            self.due = due
            self.warning = warning
            self.warningLead = warningLead
        }

        /// The reminder identifier of the prompt shown when a check-in falls due.
        static let dueID = "check-in.due"
        /// The reminder identifier of the last-chance warning.
        static let warningID = "check-in.warning"
    }
}

// MARK: Prompts

extension CheckInTimer {
    /// Schedules the prompts for the check-in waiting, or removes them when none is.
    func updatePrompts() {
        guard let prompts else { return }
        var wanted: [String: (content: NotificationContent, date: Date)] = [:]
        switch phase {
        case .waiting(let due):
            wanted[Prompts.dueID] = (prompts.due, due)
            if let warning = prompts.warning, let plan {
                let escalatesAt = due.addingTimeInterval(plan.gracePeriod.seconds)
                let warningDate = max(due, escalatesAt.addingTimeInterval(-prompts.warningLead.seconds))
                wanted[Prompts.warningID] = (warning, warningDate)
            }
        case .due:
            // The prompts scheduled while it waited show now, or have shown.
            return
        case .idle, .escalated:
            break
        }
        let scheduled = scheduledPrompts
        let removed = scheduled.keys.filter { wanted[$0] == nil }
        let changed = wanted.filter { scheduled[$0.key] != $0.value.date }
        guard !removed.isEmpty || !changed.isEmpty else { return }
        scheduledPrompts = wanted.mapValues(\.date)
        let previous = promptChange
        let reminders = prompts.reminders
        let log = log
        promptChange = Task {
            await previous?.value
            if !removed.isEmpty {
                await reminders.remove(removed.sorted())
                log.debug("Removed \(removed.count) check-in prompt(s)")
            }
            for (id, prompt) in changed.sorted(by: { $0.key < $1.key }) {
                do {
                    try await reminders.schedule(prompt.content, id: id, trigger: .date(prompt.date))
                    log.debug("Scheduled a check-in prompt")
                } catch {
                    log.warning("Couldn't schedule a check-in prompt, so the person may not be asked: \(error)")
                }
            }
        }
    }
}
