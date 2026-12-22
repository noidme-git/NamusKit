import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitSafety

/// The prompts' buttons check in and snooze through the timer, a tap on a prompt goes where the app says, and every
/// answer is logged under "safety.check-in-actions" without the person's details.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CheckInActionsTests {
    let clock: ManualClock
    let sender = FakeAlertSender()
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let scheduler: InMemoryNotificationScheduler
    let notifier: Notifier

    init() {
        let clock = ManualClock()
        self.clock = clock
        scheduler = InMemoryNotificationScheduler(now: { clock.date })
        notifier = Notifier(scheduler: scheduler, clock: clock, now: { clock.date })
    }

    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// A timer whose prompts carry `actions`' buttons, answered once the notifier has the registry's entries, and which
    /// hands its missed check-ins to `escalations`, if any.
    func makeTimer(
        with actions: CheckInActions,
        escalations: (any EscalationScheduler)? = nil
    ) async -> CheckInTimer {
        let timer = makeUnregisteredTimer(with: actions, escalations: escalations)
        var registry = Registry()
        actions.register(into: &registry, for: timer)
        await setUpNotifier(with: registry)
        return timer
    }

    /// A timer whose prompts, under `path`, carry `actions`' buttons, which nothing answers yet.
    func makeUnregisteredTimer(
        with actions: CheckInActions,
        path: String = "check-ins",
        escalations: (any EscalationScheduler)? = nil
    ) -> CheckInTimer {
        let clock = clock
        return CheckInTimer(
            sender: sender,
            locator: Locator(source: source, clock: clock, now: { clock.date }),
            prompts: actions.prompts(
                reminders: Reminders(notifier: notifier),
                due: NotificationContent(title: "Time to check in"),
                warning: NotificationContent(title: "Check in now")
            ),
            escalations: escalations,
            path: path,
            clock: clock,
            now: { clock.date },
            calendar: CheckInPlanTests.utc
        )
    }

    /// Gives the notifier the categories and handlers in `registry`, as an app does as it starts.
    func setUpNotifier(with registry: Registry) async {
        await notifier.setCategories(registry.entries(of: NotificationCategory.self))
        notifier.setHandlers(registry.entries(of: NotificationHandler.self))
    }

    /// Starts `timers` hourly, and lets their first check-in fall due.
    func startAndFallDue(_ timers: CheckInTimer...) async throws {
        for timer in timers {
            try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        }
        #expect(await eventually { scheduler.pending.count == 2 * timers.count })
        await clock.waitForSleepers(count: timers.count)
        clock.advance(by: .seconds(3600))
        #expect(await eventually { timers.allSatisfy { $0.state == .due(since: at(3600), escalatesAt: at(4200)) } })
    }

    func at(_ seconds: Double) -> Date {
        testStartDate.addingTimeInterval(seconds)
    }

    /// The identifier the timer's due prompt is scheduled under.
    let duePrompt = "safety.check-ins.due"

    /// Shows the prompt that's due now, as the system would at its date.
    func showDuePrompt() async {
        #expect(await eventually { scheduler.pending.contains { $0.id == duePrompt } })
        scheduler.deliver(duePrompt)
    }

    /// Shows `prompt` again, as the system keeps a notification the person hasn't answered.
    func showAgain(_ prompt: DeliveredNotification) {
        scheduler.receivePush(prompt.content, id: prompt.id)
    }

    @Test func theCategoryOffersBothButtonsAndBothNeedTheDeviceUnlocked() {
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later")
        #expect(actions.category.id == "safety.check-in")
        #expect(actions.category.actions.map(\.id) == [CheckInActions.checkInActionID, CheckInActions.snoozeActionID])
        #expect(actions.category.actions.map(\.title) == ["I'm safe", "Later"])
        #expect(actions.category.actions.allSatisfy { $0.requiresUnlock })
    }

    @Test func thePromptsCarryTheButtonsCategory() async throws {
        let actions = CheckInActions(categoryID: "walk-home", checkInTitle: "I'm safe", snoozeTitle: "Later")
        let timer = await makeTimer(with: actions)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        #expect(scheduler.pending.allSatisfy { $0.content.categoryIdentifier == "walk-home" })
        #expect(scheduler.categories.map(\.id) == ["walk-home"])
    }

    @Test func theButtonsSnoozeAndCheckInThroughTheTimer() async throws {
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", log: log)
        let timer = await makeTimer(with: actions)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        // The prompts are scheduled ahead, before the check-in falls due.
        #expect(await eventually { scheduler.pending.count == 2 })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3600))
        #expect(await eventually { timer.state == .due(since: at(3600), escalatesAt: at(4200)) })

        await showDuePrompt()
        #expect(await scheduler.chooseAction(CheckInActions.snoozeActionID, on: duePrompt))
        #expect(timer.state == .waiting(due: at(3600 + 600)))

        await showDuePrompt()
        #expect(await scheduler.chooseAction(CheckInActions.checkInActionID, on: duePrompt))
        #expect(timer.state == .waiting(due: at(3600 + 3600)))
        #expect(timer.lastCheckInDate == at(3600))
        await settle()
        #expect(sender.attempts.isEmpty)

        expectEntry(.info, "The person snoozed a check-in from a prompt")
        expectEntry(.info, "The person checked in from a prompt")
        expectNothingPersonal()
    }

    @Test func eachButtonReturnsOnlyOnceTheEscalationSchedulerHasTheNewDate() async throws {
        let server = FakeEscalationScheduler()
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", log: log)
        let timer = await makeTimer(with: actions, escalations: server)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        #expect(await eventually { server.held.map(\.date) == [at(4210)] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1200))

        // The server is slow: the system mustn't suspend the app before it has the new date.
        let (scheduler, duePrompt) = (scheduler, duePrompt)
        await showDuePrompt()
        server.hold()
        let checkedIn = Flag()
        let checkingIn = Task {
            await scheduler.chooseAction(CheckInActions.checkInActionID, on: duePrompt)
            checkedIn.set()
        }
        #expect(await eventually { server.heldCallCount == 1 })
        await settle()
        #expect(checkedIn.isSet == false)
        #expect(timer.state == .waiting(due: at(1200 + 3600)))
        server.release()
        await checkingIn.value
        #expect(server.held.map(\.date) == [at(1200 + 3600 + 610)])

        await showDuePrompt()
        server.hold()
        let snoozed = Flag()
        let snoozing = Task {
            await scheduler.chooseAction(CheckInActions.snoozeActionID, on: duePrompt)
            snoozed.set()
        }
        #expect(await eventually { server.heldCallCount == 1 })
        await settle()
        #expect(snoozed.isSet == false)
        server.release()
        await snoozing.value
        #expect(server.held.map(\.date) == [at(1200 + 3600 + 600 + 610)])
    }

    @Test func tappingAPromptGoesWhereTheAppSaysAndOtherEventsAreIgnored() async throws {
        let opened = OpenedPrompts()
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", log: log) { prompt in
            opened.append(prompt.id)
        }
        let timer = await makeTimer(with: actions)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        await showDuePrompt()
        let prompt = try #require(scheduler.delivered.first { $0.id == duePrompt })

        // Answering a prompt takes it down, so it's shown again before each answer.
        #expect(await scheduler.open(duePrompt))
        #expect(opened.ids == [duePrompt])
        showAgain(prompt)
        #expect(await scheduler.dismiss(duePrompt))
        showAgain(prompt)
        #expect(await scheduler.chooseAction("something-else", on: duePrompt))
        #expect(timer.state == .waiting(due: at(3600)))

        expectEntry(.info, "The person opened a check-in prompt")
        expectEntry(.debug, "Ignored a check-in prompt's event: it isn't one of its buttons")
        expectNothingPersonal()
    }

    @Test func eachButtonGoesToTheTimerWhosePromptItsOn() async throws {
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", log: log)
        let walk = makeUnregisteredTimer(with: actions, path: "walk")
        let daily = makeUnregisteredTimer(with: actions, path: "daily")
        var registry = Registry()
        actions.register(into: &registry, for: walk, daily)
        await setUpNotifier(with: registry)
        try await startAndFallDue(walk, daily)

        #expect(scheduler.deliver("safety.walk.due"))
        #expect(await scheduler.chooseAction(CheckInActions.checkInActionID, on: "safety.walk.due"))
        #expect(walk.state == .waiting(due: at(3600 + 3600)))
        #expect(daily.state == .due(since: at(3600), escalatesAt: at(4200)))

        #expect(scheduler.deliver("safety.daily.due"))
        #expect(await scheduler.chooseAction(CheckInActions.snoozeActionID, on: "safety.daily.due"))
        #expect(daily.state == .waiting(due: at(3600 + 600)))
        #expect(walk.state == .waiting(due: at(3600 + 3600)))
    }

    @Test func aButtonOnThePromptOfATimerTheActionsDontAnswerForChangesNoTimer() async throws {
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", log: log)
        let daily = await makeTimer(with: actions)
        // The walk's prompts carry the same buttons, but the actions answer only for the daily timer.
        let walk = makeUnregisteredTimer(with: actions, path: "walk")
        try await startAndFallDue(daily, walk)

        #expect(scheduler.deliver("safety.walk.due"))
        #expect(await scheduler.chooseAction(CheckInActions.checkInActionID, on: "safety.walk.due"))
        #expect(daily.state == .due(since: at(3600), escalatesAt: at(4200)))
        #expect(walk.state == .due(since: at(3600), escalatesAt: at(4200)))
        expectEntry(.warning, "Ignored a button on a prompt of a timer the actions don't answer for")
        expectNothingPersonal()
    }

    @Test func aSnoozeTheTimerTurnsDownIsLoggedAndChangesNothing() async throws {
        let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "Later", snoozeDuration: .zero, log: log)
        let timer = await makeTimer(with: actions)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        await showDuePrompt()

        #expect(await scheduler.chooseAction(CheckInActions.snoozeActionID, on: duePrompt))
        #expect(timer.state == .waiting(due: at(3600)))
        expectEntry(.warning, "Couldn't snooze from a prompt: SafetyError.invalidDuration")
        expectNothingPersonal()
    }
}

extension CheckInActionsTests {
    /// Expects an entry at `level` under "safety.check-in-actions" whose message holds `fragment`.
    func expectEntry(_ level: LogLevel, _ fragment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == "safety.check-in-actions" && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, only under the actions' category, and no message to show a prompt's text or
    /// identifier.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "safety.check-in-actions", sourceLocation: sourceLocation)
            let message = entry.message.lowercased()
            for personal in ["time to check in", "check in now", "check-ins.due", "i'm safe", "600.0 seconds"] {
                #expect(message.contains(personal) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// The prompts the app was asked to open, in order.
final class OpenedPrompts: Sendable {
    private let state = Mutex<[String]>([])

    var ids: [String] {
        state.withLock { $0 }
    }

    func append(_ id: String) {
        state.withLock { $0.append(id) }
    }
}
