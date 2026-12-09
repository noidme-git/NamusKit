import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - Check-ins

extension LogCoverageTests {
    @Test func checkInsLogEachStepFromTheStartToTheAllClear() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let timer = makeTimer(prompts: makePrompts(scheduler), store: store)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        try timer.snooze(for: .seconds(60))
        timer.checkIn()
        await pass(3600)
        await expectEntryEventually(.debug, "safety.check-ins", "The check-ins went from waiting to due")
        try timer.snooze(for: .seconds(60))
        await pass(60)
        await expectEntryEventually(.info, "safety.check-ins", "A check-in fell due")
        timer.checkIn()

        // Missed, but checked in as it waits for a location: nothing goes.
        await pass(3600)
        await pass(600)
        await expectEntryEventually(.debug, "safety.check-ins", "Waiting up to 10.0 seconds for a location")
        timer.checkIn()

        // Missed, and gone.
        await pass(3600)
        locations.setInitialUpdates([.location(sampleLocation(at: clock.date.addingTimeInterval(600)))])
        await pass(600)
        #expect(await eventually { timer.state.logName == "escalated" })
        timer.checkIn()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear] })
        timer.stop()
        #expect(await eventually { store.load("safety.check-ins") == nil })
        await expectEntryEventually(.debug, "safety.check-ins", "Removed 2 check-in prompt(s)")

        let category = "safety.check-ins"
        expectEntry(.info, category, "Started check-ins for 1 recipient(s), every 3600.0 seconds, grace 600.0 seconds")
        expectEntry(.info, category, "the first is due in 3600.0 seconds")
        expectEntry(.debug, category, "The check-ins' next step, from waiting, is in 3600.0 seconds")
        expectEntry(.debug, category, "Kept the check-ins for the next launch")
        expectEntry(.debug, category, "The check-ins went from idle to waiting")
        expectEntry(.debug, category, "Scheduled a check-in prompt")
        expectEntry(.info, category, "Snoozed the next check-in for 60.0 seconds")
        expectEntry(.info, category, "Checked in before the check-in fell due")
        expectEntry(.info, category, "A check-in fell due: it goes to the recipients in 600.0 seconds")
        expectEntry(.info, category, "Snoozed the check-in due for 60.0 seconds")
        expectEntry(.info, category, "Checked in")
        expectEntry(.info, category, "Missed a check-in: telling 1 recipient(s)")
        expectEntry(.info, category, "Checked in as the missed check-in waited for a location: it won't go")
        expectEntry(.debug, category, "Dropped missedCheckIn")
        expectEntry(.info, category, "Raised missedCheckIn")
        expectEntry(.debug, category, "The check-ins went from due to escalated")
        expectEntry(.info, category, "Checked in after the missed check-in went: sending the all-clear")
        expectEntry(.info, category, "Ended missedCheckIn")
        expectEntry(.info, category, "Stopped check-ins")
        expectEntry(.info, category, "Delivered allClear")
        expectEntry(.debug, category, "Forgot the kept check-ins: nothing is left to do")
        expectEntry(.info, "safety.reminders", "Scheduled reminder \(token("check-in.due"))")
        expectNothingPersonal()
    }

    @Test func checkInsLogWhatTheyTurnDown() async throws {
        let timer = makeTimer()
        #expect(throws: SafetyError.notRunning) { try timer.snooze(for: .seconds(60)) }
        #expect(throws: SafetyError.invalidDuration) { try timer.snooze(for: .zero) }
        #expect(throws: SafetyError.noRecipients) { try timer.start(CheckInTimerTests.hourly, alerting: []) }
        #expect(throws: SafetyError.invalidDuration) {
            try timer.start(CheckInTimer.Plan(schedule: .every(.zero)), alerting: [.sam])
        }
        timer.checkIn()
        timer.stop()
        timer.retry()
        timer.policy.retry.maximumAttempts = 3

        try timer.start(CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9))), alerting: [.sam])
        timer.checkIn()
        timer.stop()
        try timer.start(CheckInTimer.Plan(schedule: .once(after: .seconds(60))), alerting: [.sam])
        timer.checkIn()

        locations.setInitialUpdates([.location(sampleLocation(at: clock.date.addingTimeInterval(4200)))])
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        await pass(3600)
        await pass(600)
        #expect(await eventually { timer.state.logName == "escalated" })
        #expect(throws: SafetyError.alreadyEscalated) { try timer.snooze(for: .seconds(60)) }
        #expect(throws: SafetyError.alreadyEscalated) { try timer.start(CheckInTimerTests.hourly, alerting: [.sam]) }
        timer.stop()

        let category = "safety.check-ins"
        expectEntry(.warning, category, "Didn't snooze: no check-ins are running")
        expectEntry(.warning, category, "Didn't snooze the check-in: the time isn't positive")
        expectEntry(.warning, category, "Didn't start check-ins: there's no one to tell")
        expectEntry(.warning, category, "Didn't start check-ins: SafetyError.invalidDuration")
        expectEntry(.debug, category, "No check-ins running: the check-in does nothing")
        expectEntry(.debug, category, "No check-ins running: the stop does nothing")
        expectEntry(.debug, category, "No alert to try again")
        expectEntry(.notice, category, "The check-in policy changed: location within 10.0 seconds")
        expectEntry(.notice, category, "updates none, attempts 3")
        expectEntry(.info, category, "Started check-ins for 1 recipient(s), on a calendar, grace 900.0 seconds")
        expectEntry(.info, category, "Checked in too early to count for the next check-in")
        expectEntry(.info, category, "Stopped check-ins")
        expectEntry(.warning, category, "Didn't snooze: the missed check-in has gone")
        expectEntry(.warning, category, "Didn't start check-ins: a missed check-in is open")
        expectEntry(.info, category, "The check-in plan is over")
        expectEntry(.info, category, "Stopped check-ins: the missed check-in stays open until the person checks in")
        expectNothingPersonal()
    }

    @Test func checkInsLogWhatTheyKeepPickUpRetryAndForget() async throws {
        store.save(Data("not check-ins".utf8), to: "safety.check-ins")
        _ = makeTimer(store: store)
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        scheduler.failure = .notAllowed
        sender.failAlways(.sam)
        var first: CheckInTimer? = makeTimer(
            policy: CheckInTimer.Policy(retry: SafetyAlert.RetryPolicy(maximumAttempts: 1)),
            prompts: makePrompts(scheduler),
            store: store
        )
        try first?.start(CheckInTimerTests.hourly, alerting: [.sam])
        await expectEntryEventually(.warning, "safety.check-ins", "Couldn't schedule a check-in prompt")
        first = nil

        clock.advance(by: .seconds(3 * 3600))
        locations.setInitialUpdates([.location(here)])
        let oneTry = CheckInTimer.Policy(retry: SafetyAlert.RetryPolicy(maximumAttempts: 1))
        let second = makeTimer(policy: oneTry, store: store)
        #expect(await eventually { second.incident?.deliveries.first?.status == .failed(failures: 1) })
        sender.recover(.sam)
        second.retry()
        #expect(await eventually { sender.delivered.count == 1 })

        var registry = Registry()
        second.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let category = "safety.check-ins"
        expectEntry(.error, category, "Couldn't read the check-ins kept from before, so they're forgotten: ")
        expectEntry(
            .warning,
            category,
            "Couldn't schedule a check-in prompt, so the person may not be asked: NotificationError.notAllowed"
        )
        let reminder = token("check-in.due")
        expectEntry(.error, "safety.reminders", "Couldn't schedule reminder \(reminder): NotificationError.notAllowed")
        expectEntry(.notice, category, "Picked up the check-ins kept from before: waiting")
        expectEntry(.debug, category, "The check-ins' next step, from waiting, is in 0.0 seconds")
        expectEntry(.error, category, "after 1 failure(s): FakeAlertSender.Failure.offline")
        expectEntry(.info, category, "Trying 1 alert(s) again")
        expectEntry(.info, category, "Forgot the check-ins for a data wipe, without sending anything more")
        expectNothingPersonal()
    }
}

// MARK: - Reminders

extension LogCoverageTests {
    @Test func remindersLogWhatBecomesOfEach() async throws {
        let clock = clock
        let mutes = MuteList(store: InMemoryFileStore(), policy: MutePolicy { content in
            content.subtitle == "quiet" ? .quiet : .holdBack
        }, now: { clock.date })
        try mutes.mute("zebra-thread")
        let scheduler = InMemoryNotificationScheduler(now: { clock.date })
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, clock: clock, now: { clock.date })
        let reminders = ReminderSchedule(notifier: notifier, log: log)
        let later = NotificationTrigger.date(clock.date.addingTimeInterval(3600))

        try await reminders.schedule(NotificationContent(title: "Leaving soon?"), id: "zebra-route", trigger: later)
        try await reminders.schedule(
            NotificationContent(title: "Quiet", subtitle: "quiet", threadIdentifier: "zebra-thread"),
            id: "zebra-quiet"
        )
        try await reminders.schedule(
            NotificationContent(title: "Held", threadIdentifier: "zebra-thread"),
            id: "zebra-held"
        )
        await #expect(throws: NotificationError.emptyContent) {
            try await reminders.schedule(NotificationContent(), id: "zebra-empty")
        }
        _ = await reminders.reminders()
        await reminders.remove(["zebra-route"])
        await reminders.removeAll()

        let category = "safety.reminders"
        expectEntry(.info, category, "Scheduled reminder \(token("zebra-route"))")
        expectEntry(.notice, category, "Scheduled reminder \(token("zebra-quiet")) quietly: its thread is muted")
        expectEntry(.notice, category, "Reminder \(token("zebra-held")) was held back")
        let empty = token("zebra-empty")
        expectEntry(.error, category, "Couldn't schedule reminder \(empty): NotificationError.emptyContent")
        expectEntry(.debug, category, "Read 1 pending reminder(s)")
        expectEntry(.info, category, "Removed 1 reminder(s)")
        expectEntry(.info, category, "Removed every reminder: 1")
        expectNothingPersonal()
    }
}
