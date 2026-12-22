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
        source.report(sampleLocation(at: clock.date.addingTimeInterval(600)))
        await pass(600)
        #expect(await eventually { timer.state.logName == "escalated" })
        timer.checkIn()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear] })
        timer.stop()
        #expect(await eventually { (try? store.load("check-ins")) == nil })
        await expectEntryEventually(.debug, "safety.check-ins", "Removed 2 check-in prompt(s)")

        let category = "safety.check-ins"
        expectEntry(.info, category, "Started check-ins for 1 recipient(s), repeating, grace 600.0 seconds")
        expectEntry(.debug, category, "Waiting for the check-ins' next step, from waiting")
        expectEntry(.debug, category, "Waiting for the check-ins' next step, from due")
        expectEntry(.debug, category, "Kept the check-ins for the next launch")
        expectEntry(.debug, category, "The check-ins went from idle to waiting")
        expectEntry(.debug, category, "Scheduled a check-in prompt")
        expectEntry(.info, category, "Snoozed the next check-in")
        expectEntry(.info, category, "Checked in before the check-in fell due")
        expectEntry(.info, category, "A check-in fell due: it goes to the recipients in 600.0 seconds")
        expectEntry(.info, category, "Snoozed the check-in due")
        expectEntry(.info, category, "Checked in")
        expectEntry(.info, category, "Missed a check-in: telling 1 recipient(s)")
        expectEntry(.info, category, "Checked in as the missed check-in waited for a location: it won't go")
        expectEntry(.debug, category, "Dropped missedCheckIn")
        expectEntry(.info, category, "Raised missedCheckIn")
        expectEntry(.debug, category, "The check-ins went from due to escalated")
        expectEntry(.info, category, "Checked in after the missed check-in went: sending the all-clear")
        expectEntry(.info, category, "Ended missedCheckIn")
        expectEntry(.info, category, "Stopped check-ins")
        expectEntry(.info, category, "Sent allClear")
        expectEntry(.debug, category, "Forgot the kept check-ins: nothing is left to do")
        expectEntry(.info, "safety.reminders", "Scheduled reminder \(token("check-ins.due"))")
        expectNothingPersonal()
        // Neither the plan's interval nor the wait to a step, which with an entry's date tell when the person checks
        // in, is ever written.
        #expect(sink.entries.allSatisfy { !$0.message.contains("3600.0") && !$0.message.contains("60.0 seconds") })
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

        source.report(sampleLocation(at: clock.date.addingTimeInterval(4200)))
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
        expectEntry(.notice, category, "The check-in policy changed: location exact within 10.0 seconds")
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
        try store.save(damagedFile("not check-ins"), to: "check-ins")
        _ = makeTimer(store: store)
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        scheduler.failure = .notAllowed
        sender.failAlways(.sam)
        var first: CheckInTimer? = makeTimer(
            policy: .oneTry,
            prompts: makePrompts(scheduler),
            store: store
        )
        try first?.start(CheckInTimerTests.hourly, alerting: [.sam])
        await expectEntryEventually(.warning, "safety.check-ins", "Couldn't schedule a check-in prompt")
        first = nil

        clock.advance(by: .seconds(3 * 3600))
        source.report(here)
        let second = makeTimer(policy: .oneTry, store: store)
        #expect(await eventually { second.incident?.deliveries.first?.status == .failed(failures: 1) })
        sender.recover(.sam)
        second.retry()
        #expect(await eventually { sender.delivered.count == 1 })

        var registry = Registry()
        second.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let category = "safety.check-ins"
        expectEntry(.error, category, "Couldn't read what was kept for the check-ins, so it's forgotten: ")
        expectEntry(
            .warning,
            category,
            "Couldn't schedule a check-in prompt, so the person may not be asked: NotificationError.notAllowed"
        )
        let reminder = token("check-ins.due")
        expectEntry(.error, "safety.reminders", "Couldn't schedule reminder \(reminder): NotificationError.notAllowed")
        expectEntry(.notice, category, "Picked up the check-ins kept from before: waiting")
        expectEntry(.debug, category, "Waiting for the check-ins' next step, from waiting")
        expectEntry(.error, category, "after 1 failure(s): FakeAlertSender.Failure.offline")
        expectEntry(.info, category, "Trying 1 alert(s) again now")
        expectEntry(.info, category, "Forgot the check-ins for a data wipe, without sending anything more")
        expectNothingPersonal()
    }
}

// MARK: - The escalation scheduler

extension LogCoverageTests {
    @Test func checkInsLogWhatTheyHandToTheEscalationScheduler() async throws {
        let server = FakeEscalationScheduler()
        server.fail(times: 1)
        let timer = makeTimer(escalations: server, store: store)
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        await expectEntryEventually(.debug, "safety.check-ins", "Trying the escalation scheduler again in 2.0 seconds")
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(2))
        #expect(await eventually { server.held.count == 1 })
        timer.stop()
        #expect(await eventually { server.held.isEmpty })

        // A scheduler that never answers is given up on as the retry policy says.
        let unreachable = FakeEscalationScheduler()
        unreachable.fail(times: 2)
        let other = makeTimer(policy: .oneTry, escalations: unreachable)
        try other.start(CheckInTimerTests.hourly, alerting: [.sam])
        await expectEntryEventually(.error, "safety.check-ins", "Gave up handing the missed check-in")

        // A data wipe removes what the scheduler holds, and says when it can't.
        let wiped = makeTimer(escalations: server)
        try wiped.start(CheckInTimerTests.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })
        server.fail(times: 1)
        var registry = Registry()
        wiped.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        other.retry()
        #expect(await eventually { unreachable.calls == ["schedule", "schedule"] })

        let category = "safety.check-ins"
        expectEntry(.debug, category, "to the escalation scheduler: it counts as held now")
        expectEntry(.warning, category, "Couldn't update the escalation scheduler, failure 1: FakeEscalationScheduler")
        expectEntry(.info, category, "Gave the escalation scheduler the next missed check-in")
        expectEntry(.info, category, "for 1 recipient(s)")
        expectEntry(.info, category, "Removed the missed check-in the escalation scheduler held: it won't go")
        expectEntry(.error, category, "after 1 failure(s), so it goes only while the app runs")
        expectEntry(.info, category, "Trying the escalation scheduler again now")
        expectEntry(
            .notice,
            category,
            "The escalation scheduler's missed check-ins are removed until it answers, even after the wipe"
        )
        expectEntry(.debug, category, "The escalation scheduler hasn't taken the latest change: it's tried again")
        expectNothingPersonal()
    }

    @Test func checkInsLogCallsThatChangeOnTheirWayAndAHandOffThatTakesTooLong() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server)

        // A schedule replaced while it's with the scheduler, which then answers.
        server.hold()
        try timer.start(CheckInTimerTests.hourly, alerting: [.sam])
        #expect(await eventually { server.heldCallCount == 1 })
        try timer.snooze(for: .seconds(60))
        server.release()
        await timer.waitForHandOff()
        #expect(server.calls.count == 2)

        // One replaced, which then fails.
        #expect(await eventually { timer.heldEscalations.confirmed != nil })
        server.hold()
        try timer.snooze(for: .seconds(60))
        #expect(await eventually { server.heldCallCount == 1 })
        server.fail(times: 1)
        try timer.snooze(for: .seconds(60))
        server.release()
        #expect(await eventually { server.calls.count == 4 })

        // A scheduler that doesn't answer.
        #expect(await eventually { timer.heldEscalations.confirmed != nil })
        server.hold()
        try timer.snooze(for: .seconds(60))
        let waiting = Task { await timer.waitForHandOff(timeLimit: .seconds(20)) }
        #expect(await eventually { server.heldCallCount == 1 })
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(20))
        await waiting.value
        server.release()

        let category = "safety.check-ins"
        expectEntry(.debug, category, "changed on its way to the scheduler")
        expectEntry(.warning, category, "Couldn't update the escalation scheduler: FakeEscalationScheduler")
        expectEntry(.debug, category, "The missed check-in to hand over changed meanwhile: trying the scheduler again")
        expectEntry(.debug, category, "Handed the latest change to the prompts and the escalation scheduler")
        expectEntry(.notice, category, "Stopped waiting for the hand-off after 20.0 seconds: it goes on while the app")
        expectNothingPersonal()
    }
}

// MARK: - A launch before the first unlock

extension LogCoverageTests {
    @Test func checkInsLogWhatTheyLeaveAloneUntilWhatTheyKeptCanBeRead() async throws {
        var first: CheckInTimer? = makeTimer(store: store)
        try first?.start(CheckInTimerTests.hourly, alerting: [.sam])
        first = nil
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let timer = makeTimer(store: locked)
        #expect(throws: SafetyError.storeUnavailable) { try timer.start(CheckInTimerTests.hourly, alerting: [.sam]) }
        #expect(throws: SafetyError.storeUnavailable) { try timer.snooze(for: .seconds(60)) }
        timer.checkIn()
        timer.stop()
        var registry = Registry()
        timer.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
        locked.stopFailing()
        timer.reload()

        let nothingKept = FaultInjectingFileStore()
        nothingKept.fail([.load], with: CoreError.deviceLocked)
        let empty = makeTimer(store: nothingKept)
        nothingKept.stopFailing()
        empty.reload()

        let category = "safety.check-ins"
        expectEntry(.warning, category, "The check-ins kept from before can't be read yet: nothing changes until")
        expectEntry(.debug, category, "The check-ins kept from before still can't be read")
        expectEntry(.warning, category, "Didn't start check-ins: the ones kept from before can't be read yet")
        expectEntry(.warning, category, "Didn't snooze: the check-ins kept from before can't be read yet")
        expectEntry(.error, category, "Couldn't check in: the check-ins kept from before can't be read yet")
        expectEntry(.error, category, "Couldn't stop the check-ins: the ones kept from before can't be read yet")
        expectEntry(.error, category, "Couldn't forget the check-ins for a data wipe: what they kept can't be read yet")
        expectEntry(.notice, category, "Picked up the check-ins kept from before: waiting")
        expectEntry(.notice, category, "Read what the check-ins kept from before: nothing")
        expectNothingPersonal()
    }

    @Test func aDataWipeLogsForgettingCheckInsANewerVersionKeptUnread() async throws {
        try store.save(CheckInTimerTests.keptByNewerVersion, to: "check-ins")
        let timer = makeTimer(store: store)
        var registry = Registry()
        timer.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        expectEntry(.notice, "safety.check-ins", "Forgetting the check-ins a newer version kept without reading them")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhatItLeavesAloneUntilWhatItKeptCanBeRead() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { sender.delivered.count == 1 })
        first = nil
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let sos = makeSOS(store: locked)
        sos.reload()
        try await startAndCountDown(sos, alerting: [.ana], at: here)
        #expect(await eventually { sender.kinds(deliveredTo: .ana) == [.sos] })
        locked.stopFailing()
        sos.reload()
        sos.stop()
        await expectEntryEventually(.notice, "safety.sos", "Picked up the SOS kept from before: active")

        let nothingKept = FaultInjectingFileStore()
        nothingKept.fail([.load], with: CoreError.deviceLocked)
        let empty = makeSOS(store: nothingKept)
        nothingKept.stopFailing()
        empty.reload()

        let category = "safety.sos"
        expectEntry(.warning, category, "The SOS kept from before can't be read yet: it stays as it is until it can")
        expectEntry(.debug, category, "The SOS kept from before still can't be read")
        expectEntry(.warning, category, "The SOS kept from before can't be read yet: this one goes, but isn't kept")
        expectEntry(.debug, category, "Left the kept SOS as it is: it can't be read yet")
        expectEntry(.debug, category, "An SOS is under way: the one kept from before is picked up once it's over")
        expectEntry(.notice, category, "Picked up the SOS kept from before: active")
        expectEntry(.notice, category, "Read what the SOS kept from before: nothing")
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
        let reminders = Reminders(notifier: notifier, log: log)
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
        _ = await reminders.pending()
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

extension AlertPolicy {
    /// One try for each alert and each call to the escalation scheduler, and no location updates.
    static let oneTry = AlertPolicy(
        locationUpdateInterval: nil,
        retry: .exactly(from: .seconds(2), maximumAttempts: 1)
    )
}
