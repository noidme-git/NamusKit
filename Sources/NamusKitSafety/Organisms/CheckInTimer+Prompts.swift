import Foundation
import NamusKitCore
import NamusKitNotifications

extension CheckInTimer {
    /// The notifications that ask the person to check in, scheduled ahead of time so they show while the app isn't
    /// running.
    ///
    /// Give them a category whose actions check in and snooze, and route those actions to ``CheckInTimer/checkIn()``
    /// and ``CheckInTimer/snooze(for:)``. Keep the actions' default, which needs the device unlocked, so whoever holds
    /// a locked phone can't say the person is safe. The timer's prompts take their identifiers from its path, so
    /// timers with paths of their own can share one ``Reminders``.
    public struct Prompts: Sendable {
        /// Where the prompts are scheduled.
        public var reminders: Reminders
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
            reminders: Reminders,
            due: NotificationContent,
            warning: NotificationContent? = nil,
            warningLead: Duration = .seconds(5 * 60)
        ) {
            self.reminders = reminders
            self.due = due
            self.warning = warning
            self.warningLead = warningLead
        }
    }
}

// MARK: Prompts

extension CheckInTimer {
    /// The reminder identifiers of the timer's prompts: the one shown when a check-in falls due, and the last-chance
    /// warning.
    var promptIDs: (due: String, warning: String) {
        ("\(path).due", "\(path).warning")
    }

    /// Both of the timer's prompts, for no date, as a run before may have left them: counted as scheduled, the next
    /// update removes those it doesn't want.
    var promptsARunBeforeMayHaveLeft: [String: Date] {
        [promptIDs.due: .distantPast, promptIDs.warning: .distantPast]
    }

    /// Whether `notification` is one of the timer's prompts.
    func isPrompt(_ notification: DeliveredNotification) -> Bool {
        guard let id = prompts?.reminders.reminderID(ofNotification: notification.id) else { return false }
        return id == promptIDs.due || id == promptIDs.warning
    }

    /// Schedules the prompts for the check-in waiting, or removes them when none is.
    func updatePrompts() {
        guard let prompts else { return }
        var wanted: [String: (content: NotificationContent, date: Date)] = [:]
        switch phase {
        case .waiting(let due):
            wanted[promptIDs.due] = (prompts.due, due)
            if let warning = prompts.warning, let plan {
                let escalatesAt = due.addingTimeInterval(plan.gracePeriod.timeInterval)
                let warningDate = max(due, escalatesAt.addingTimeInterval(-prompts.warningLead.timeInterval))
                wanted[promptIDs.warning] = (warning, warningDate)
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
