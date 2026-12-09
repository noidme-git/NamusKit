import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// Every operation in this kit that sends, retries or gives up on an alert, follows or does without a location,
/// changes an SOS or the check-ins, keeps or picks up what it needs at the next launch, or schedules a reminder,
/// writes to the log it's given: at the level docs/KITS.md sets, under its type's category, and never with a
/// recipient, a place, a reminder's identifier or text, or an incident's or alert's identifier in the clear.
///
/// The tests' recipients and reminders are called "zebra", and their places sit at 48.858 north, 2.294 east; no
/// message may show either. They drive ``SOS``, ``CheckInTimer`` and ``ReminderSchedule`` with fakes, so they sit
/// with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let locations = FakeLocationSource()
    let store = InMemoryKeyValueStore()

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func makeSOS(_ policy: SOS.Policy = .testing, store: (any KeyValueStore)? = nil) -> SOS {
        let clock = clock
        return SOS(
            sender: sender,
            locations: locations,
            policy: policy,
            store: store,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    func makeTimer(
        policy: CheckInTimer.Policy = .standard,
        prompts: CheckInTimer.Prompts? = nil,
        store: (any KeyValueStore)? = nil
    ) -> CheckInTimer {
        let clock = clock
        return CheckInTimer(
            sender: sender,
            locations: locations,
            policy: policy,
            prompts: prompts,
            store: store,
            clock: clock,
            now: { clock.date },
            calendar: CheckInPlanTests.utc,
            log: log
        )
    }

    /// Prompts scheduled through a notifier over `scheduler`.
    func makePrompts(_ scheduler: InMemoryNotificationScheduler) -> CheckInTimer.Prompts {
        let clock = clock
        return CheckInTimer.Prompts(
            reminders: ReminderSchedule(notifier: Notifier(scheduler: scheduler, clock: clock, now: { clock.date }), log: log),
            due: NotificationContent(title: "Time to check in"),
            warning: NotificationContent(title: "Check in now")
        )
    }

    var here: Location {
        sampleLocation(at: clock.date)
    }

    /// Moves the clock on by `seconds`, once something waits on it.
    func pass(_ seconds: Double) async {
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(seconds))
    }

    /// Starts `sos`, lets it take in what the location source has, and lets the countdown run out.
    func startAndCountDown(_ sos: SOS, alerting recipients: [Recipient]) async throws {
        try sos.start(alerting: recipients)
        await clock.waitForSleepers(count: 1)
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        clock.advance(by: .seconds(5))
    }
}

// MARK: - SOS

extension LogCoverageTests {
    @Test func anSOSLogsEachStepFromItsStartToItsAllClear() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS(store: store)
        try sos.start(alerting: [.sam, .ana])
        try sos.start(alerting: [.sam])
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually { sos.state.incident?.deliveries.allSatisfy(\.status.isDelivered) == true })
        sos.cancel()
        sos.skipCountdown()
        sos.retry()
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .ana) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
        sos.stop()

        let category = "safety.sos"
        expectEntry(.info, category, "Started the SOS for 2 recipient(s), going in 5.0 seconds")
        expectEntry(.debug, category, "The SOS is on already: the start does nothing")
        expectEntry(.debug, category, "Following the location for an incident about to be raised")
        expectEntry(.debug, category, "The SOS went from idle to countingDown")
        expectEntry(.debug, category, "Got a location, fresh: true")
        expectEntry(.info, category, "The SOS countdown ended: raising it")
        expectEntry(.debug, category, "with the location it has")
        expectEntry(.info, category, "for 2 recipient(s), with a location: true")
        expectEntry(.debug, category, "for 2 recipient(s)")
        expectEntry(.debug, category, "to \(token(Recipient.sam.id)), try 1")
        expectEntry(.info, category, "to \(token(Recipient.ana.id))")
        expectEntry(.debug, category, "The SOS went from countingDown to active")
        expectEntry(.debug, category, "Kept the SOS for the next launch")
        expectEntry(.debug, category, "No SOS counting down: the cancel does nothing")
        expectEntry(.debug, category, "No SOS counting down: the skip does nothing")
        expectEntry(.debug, category, "No alert to try again")
        expectEntry(.info, category, "Stopping the SOS: the person is safe")
        expectEntry(.info, category, ": sending the all-clear")
        expectEntry(.info, category, "Delivered allClear")
        expectEntry(.debug, category, "The SOS went from active to ended")
        expectEntry(.debug, category, "Forgot the kept SOS: nothing is left to send")
        expectEntry(.debug, category, "No SOS on: the stop does nothing")
        expectNothingPersonal()
    }

    @Test func anSOSLogsFailuresRetriesAndWhatThePersonCancels() async throws {
        let sos = makeSOS(SOS.Policy(
            locationUpdateInterval: nil,
            retry: SafetyAlert.RetryPolicy(initialDelay: .seconds(1), maximumAttempts: 2)
        ))
        #expect(throws: SafetyError.noRecipients) { try sos.start(alerting: []) }
        try sos.start(alerting: [.sam])
        sos.cancel()
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.sam)
        try sos.start(alerting: [.sam])
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        sos.skipCountdown()
        #expect(await eventually {
            guard case .retrying? = sos.state.incident?.deliveries.first?.status else { return false }
            return true
        })
        await pass(1)
        #expect(await eventually { sos.state.logName == "failed(notDelivered)" })
        sender.recover(.sam)
        sos.retry()
        #expect(await eventually { sender.delivered.count == 1 })
        sos.policy.countdown = .seconds(3)
        sos.policy.countdown = .seconds(3)

        let category = "safety.sos"
        expectEntry(.warning, category, "Didn't start the SOS: there's no one to alert")
        expectEntry(.debug, category, "The SOS went from idle to failed(noRecipients)")
        expectEntry(.info, category, "Cancelled the SOS before it went")
        expectEntry(.debug, category, "The SOS went from countingDown to idle")
        expectEntry(.info, category, "Sending the SOS now, without waiting any longer")
        expectEntry(.warning, category, ", failure 1: FakeAlertSender.Failure.offline; trying again in 1.0 seconds")
        expectEntry(.error, category, "after 2 failure(s): FakeAlertSender.Failure.offline")
        expectEntry(.debug, category, "The SOS went from active to failed(notDelivered)")
        expectEntry(.info, category, "Trying 1 alert(s) again")
        expectEntry(.debug, category, "The SOS went from failed(notDelivered) to active")
        expectEntry(
            .notice,
            category,
            "The SOS policy changed: countdown 3.0 seconds, location within 10.0 seconds, updates none, attempts 2"
        )
        #expect(sink.entries.filter { $0.message.hasPrefix("The SOS policy changed") }.count == 1)
        expectNothingPersonal()
    }

    @Test func anSOSLogsHowItGetsItsLocationAndWhenItGoesWithout() async throws {
        let sos = makeSOS(SOS.Policy(locationUpdateInterval: .seconds(60)))
        try await startAndCountDown(sos, alerting: [.sam])
        await pass(5)
        #expect(await eventually { sender.delivered.count == 1 })
        locations.send(.unavailable)
        locations.send(.location(here))
        await expectEntryEventually(.info, "safety.sos", "Sending a location update for")
        await pass(60)
        await expectEntryEventually(.debug, "safety.sos", "No newer location for an update of")
        await pass(60)
        await expectEntryEventually(.debug, "safety.sos", "No fresh location for an update of")
        locations.send(.permissionChanged(LocationPermission(access: .granted(.always))))
        locations.send(.permissionChanged(LocationPermission(access: .denied)))
        await expectEntryEventually(.notice, "safety.sos", "Location isn't allowed: alerts go without it")
        locations.finishAll()
        await expectEntryEventually(.notice, "safety.sos", "The location source stopped giving locations")
        sos.stop()

        let category = "safety.sos"
        expectEntry(.debug, category, "Waiting up to 5.0 seconds for a location before raising sos")
        expectEntry(.notice, category, "No fresh location came in time for sos")
        expectEntry(.info, category, "for 1 recipient(s), with a location: false")
        expectEntry(.debug, category, "The location is unavailable for now")
        expectEntry(.debug, category, "Got a location, fresh: true")
        expectEntry(.debug, category, "Queued locationUpdate")
        expectEntry(.debug, category, "Location is allowed")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhyItGoesWithoutALocationAtOnce() async throws {
        locations.setInitialUpdates([.permissionChanged(LocationPermission(access: .denied))])
        let denied = makeSOS()
        try await startAndCountDown(denied, alerting: [.sam])
        #expect(await eventually { sender.delivered.count == 1 })
        denied.stop()

        locations.setInitialUpdates([.location(sampleLocation(at: clock.date.addingTimeInterval(-3600)))])
        let stale = makeSOS()
        try stale.start(alerting: [.sam])
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        locations.finishAll()
        await expectEntryEventually(.notice, "safety.sos", "The location source stopped giving locations")
        await pass(5)
        #expect(await eventually { sender.kinds(deliveredTo: .sam).last == .sos })
        stale.stop()

        locations.setInitialUpdates([])
        let skipped = makeSOS()
        try await startAndCountDown(skipped, alerting: [.sam])
        await clock.waitForSleepers(count: 1)
        skipped.skipCountdown()
        #expect(await eventually { sender.kinds(deliveredTo: .sam).last == .sos })

        let category = "safety.sos"
        expectEntry(.notice, category, "without waiting for a location")
        expectEntry(.notice, category, "without a fresh location: it isn't allowed")
        expectEntry(.debug, category, "Got a location, fresh: false")
        expectEntry(.notice, category, "without a fresh location: the source has stopped")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhatItKeepsPicksUpAndForgets() async throws {
        store.save(Data("not an SOS".utf8), to: "safety.sos")
        _ = makeSOS(store: store)
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana])
        #expect(await eventually { sender.delivered.count == 1 && sender.attemptCount(for: .ana) == 1 })
        first = nil

        let second = makeSOS(store: store)
        var registry = Registry()
        second.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let category = "safety.sos"
        expectEntry(.error, category, "Couldn't read the SOS kept from before, so it's forgotten: ")
        expectEntry(.notice, category, "Picked up the SOS kept from before: active")
        expectEntry(.notice, category, "Resumed ongoing sos")
        expectEntry(.notice, category, "Resumed 1 alert(s) on their way to 1 recipient(s)")
        expectEntry(.info, category, "Forgot the SOS for a data wipe, without sending anything more")
        expectEntry(.debug, category, "The SOS went from active to idle")
        expectNothingPersonal()
    }
}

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
        expectEntry(
            .info,
            category,
            "Started check-ins for 1 recipient(s), every 3600.0 seconds, grace 600.0 seconds: the first is due in 3600.0 seconds"
        )
        expectEntry(.debug, category, "The check-ins' next step, from waiting, is in 3600.0 seconds")
        expectEntry(.debug, category, "Kept the check-ins for the next launch")
        expectEntry(.debug, category, "The check-ins went from idle to waiting")
        expectEntry(.debug, category, "Scheduled a check-in prompt")
        expectEntry(.info, category, "Snoozed the next check-in for 60.0 seconds")
        expectEntry(.info, category, "Checked in before the check-in fell due")
        expectEntry(.info, category, "A check-in fell due: it goes to the recipients in 600.0 seconds unless the person checks in")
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
        expectEntry(.notice, category, "The check-in policy changed: location within 10.0 seconds, updates none, attempts 3")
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
        let second = makeTimer(policy: CheckInTimer.Policy(retry: SafetyAlert.RetryPolicy(maximumAttempts: 1)), store: store)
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
        expectEntry(.error, "safety.reminders", "Couldn't schedule reminder \(token("check-in.due")): NotificationError.notAllowed")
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
        expectEntry(.error, category, "Couldn't schedule reminder \(token("zebra-empty")): NotificationError.emptyContent")
        expectEntry(.debug, category, "Read 1 pending reminder(s)")
        expectEntry(.info, category, "Removed 1 reminder(s)")
        expectEntry(.info, category, "Removed every reminder: 1")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitSafety")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /safety(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every type that logs sets, in its sources, the category the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (type, category) in LogCoverage.categories {
            let source = try #require(try PublicTypes.sourceText(declaring: type, inKit: "NamusKitSafety"), "\(type)")
            #expect(source.contains("log.category = \"\(category)\""), "\(type) doesn't write under \(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under. The SOS and the check-in timer write their
    /// alerts' sends, retries, failures and locations under their own category.
    static let categories: [String: String] = [
        "SOS": "safety.sos",
        "CheckInTimer": "safety.check-ins",
        "ReminderSchedule": "safety.reminders",
        "CheckInActions": "safety.check-in-actions"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Recipient": "A value that names a person: the services log it only redacted.",
        "SafetyAlert": "A value: the services log each alert by its kind and its identifier, redacted, never its place.",
        "Incident": "A value: the services log each incident by its kind and its identifier, redacted.",
        "SafetyError": "A value: the error this kit throws, which the services log by its case where they throw it.",
        "AlertSender": "A protocol: the seam the services log every send, retry and failure through."
    ]
}
