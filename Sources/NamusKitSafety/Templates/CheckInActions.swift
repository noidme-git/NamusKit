import NamusKitCore
import NamusKitNotifications

/// Ready-made buttons for check-in prompts: "I'm safe" and "Snooze" on the notification itself, answered by a
/// ``CheckInTimer``, so the person can check in from the lock screen once they've unlocked.
///
/// Give the timer prompts made with ``prompts(reminders:due:warning:warningLead:)``, which carry the buttons' category,
/// and add the category and its handler to the app's registry before the notifier is set up. One set of actions
/// answers for every timer it's registered for, each with a path of its own: each button goes to the timer whose
/// prompt it's on.
///
/// ```swift
/// let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "In 10 minutes", log: log) { prompt in
///     await router.showCheckIns()
/// }
/// let checkIns = CheckInTimer(
///     sender: sender,
///     locator: locator,
///     prompts: actions.prompts(reminders: reminders, due: timeToCheckIn, warning: lastChance),
///     escalations: serverEscalations,
///     store: safetyFiles
/// )
/// actions.register(into: &registry, for: checkIns)   // or for: walkHome, daily
///
/// await notifier.setCategories(registry.entries(of: NotificationCategory.self))
/// notifier.setHandlers(registry.entries(of: NotificationHandler.self))
/// ```
///
/// Both buttons need the device unlocked, so whoever holds a locked phone can neither say the person is safe nor put
/// the alert off. Each returns only once the timer has handed the change to its prompts and its escalation scheduler,
/// or after 20 seconds (``CheckInTimer/waitForHandOff(timeLimit:)``): the system keeps an app it opened in the
/// background for the button running until then, so the app's server doesn't send a missed check-in the person has
/// just answered.
public struct CheckInActions: Sendable {
    /// The identifier of the "I'm safe" button.
    public static let checkInActionID = "safety.check-in.confirm"
    /// The identifier of the "Snooze" button.
    public static let snoozeActionID = "safety.check-in.snooze"

    /// The identifier of the prompts' notification category.
    public let categoryID: String
    /// The title of the button that checks in, in the person's language.
    public let checkInTitle: String
    /// The title of the button that snoozes, in the person's language.
    public let snoozeTitle: String
    /// How long the snooze button puts the check-in off.
    public let snoozeDuration: Duration

    private let opened: @Sendable (DeliveredNotification) async -> Void
    private let log: Log

    /// Creates the actions.
    ///
    /// - Parameters:
    ///   - categoryID: The identifier of the prompts' notification category; "safety.check-in" by default.
    ///   - checkInTitle: The title of the button that checks in.
    ///   - snoozeTitle: The title of the button that snoozes.
    ///   - snoozeDuration: How long the snooze button puts the check-in off; 10 minutes by default.
    ///   - log: Where the actions write what the person did with a prompt, under "safety.check-in-actions": never the
    ///     prompt's text, or when it was due.
    ///   - opened: What the app does when the person taps a prompt itself, such as show its check-ins; it returns once
    ///     that's done.
    public init(
        categoryID: String = "safety.check-in",
        checkInTitle: String,
        snoozeTitle: String,
        snoozeDuration: Duration = .seconds(10 * 60),
        log: Log = .disabled,
        opened: @escaping @Sendable (_ prompt: DeliveredNotification) async -> Void = { _ in }
    ) {
        var log = log
        log.category = "safety.check-in-actions"
        self.categoryID = categoryID
        self.checkInTitle = checkInTitle
        self.snoozeTitle = snoozeTitle
        self.snoozeDuration = snoozeDuration
        self.opened = opened
        self.log = log
    }

    /// The prompts' notification category, with its two buttons.
    public var category: NotificationCategory {
        NotificationCategory(id: categoryID, actions: [
            NotificationAction(id: Self.checkInActionID, title: checkInTitle),
            NotificationAction(id: Self.snoozeActionID, title: snoozeTitle)
        ])
    }

    /// Prompts for a ``CheckInTimer`` whose notifications carry the buttons.
    ///
    /// - Parameters:
    ///   - reminders: Where the prompts are scheduled.
    ///   - due: Shown when a check-in falls due.
    ///   - warning: Shown a little before a missed check-in goes; nil for none.
    ///   - warningLead: How long before it goes the warning shows; 5 minutes by default.
    public func prompts(
        reminders: Reminders,
        due: NotificationContent,
        warning: NotificationContent? = nil,
        warningLead: Duration = .seconds(5 * 60)
    ) -> CheckInTimer.Prompts {
        var due = due
        due.categoryIdentifier = categoryID
        var warning = warning
        warning?.categoryIdentifier = categoryID
        return CheckInTimer.Prompts(reminders: reminders, due: due, warning: warning, warningLead: warningLead)
    }

    /// Adds the category, and a handler that answers its buttons, to the app's registry: each button goes to the one
    /// of `timers` whose prompt it's on, and a button on any other prompt in the category changes nothing.
    ///
    /// Pass every timer whose prompts carry these actions' category, in one call: the registry keeps one handler for a
    /// category, so a later call for the same category takes the place of this one.
    public func register(into registry: inout Registry, for timers: CheckInTimer...) {
        registry.add(category)
        registry.add(NotificationHandler(category: categoryID) { [self] event in
            await handle(event, with: timers)
        })
    }

    private func handle(_ event: NotificationEvent, with timers: [CheckInTimer]) async {
        switch event {
        case .action(Self.checkInActionID, let prompt, _):
            guard let timer = await timer(showing: prompt, among: timers) else { return }
            log.info("The person checked in from a prompt")
            await timer.checkIn()
            await timer.waitForHandOff()
        case .action(Self.snoozeActionID, let prompt, _):
            guard let timer = await timer(showing: prompt, among: timers) else { return }
            do {
                try await timer.snooze(for: snoozeDuration)
                log.info("The person snoozed a check-in from a prompt")
                await timer.waitForHandOff()
            } catch {
                log.warning("Couldn't snooze from a prompt: \(error)")
            }
        case .opened(let prompt):
            log.info("The person opened a check-in prompt")
            await opened(prompt)
        case .action, .dismissed, .settingsRequested:
            log.debug("Ignored a check-in prompt's event: it isn't one of its buttons")
        }
    }

    /// The one of `timers` whose prompt `prompt` is, or nil when it's none of theirs.
    @MainActor
    private func timer(showing prompt: DeliveredNotification, among timers: [CheckInTimer]) -> CheckInTimer? {
        guard let timer = timers.first(where: { $0.isPrompt(prompt) }) else {
            log.warning("Ignored a button on a prompt of a timer the actions don't answer for")
            return nil
        }
        return timer
    }
}
