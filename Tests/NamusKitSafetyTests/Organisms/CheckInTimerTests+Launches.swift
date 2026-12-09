import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - Prompts

extension CheckInTimerTests {
    @Test func promptsAreScheduledAheadAndFollowTheCheckIns() async throws {
        let clock = clock
        let scheduler = InMemoryNotificationScheduler(now: { clock.date })
        let notifier = Notifier(scheduler: scheduler, clock: clock, now: { clock.date })
        let prompts = CheckInTimer.Prompts(
            reminders: ReminderSchedule(notifier: notifier),
            due: NotificationContent(title: "Time to check in"),
            warning: NotificationContent(title: "Check in now")
        )
        let timer = makeTimer(prompts: prompts)

        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        #expect(scheduler.pending.first { $0.id == "safety.check-in.due" }?.trigger == .date(at(3600)))
        #expect(scheduler.pending.first { $0.id == "safety.check-in.warning" }?.trigger == .date(at(3600 + 300)))

        await pass(1200)
        timer.checkIn()
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-in.due" }?.trigger == .date(at(1200 + 3600))
        })
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-in.warning" }?.trigger == .date(at(1200 + 3600 + 300))
        })

        timer.stop()
        #expect(await eventually { scheduler.pending.isEmpty })
    }

    @Test func aWarningLeadLongerThanTheGraceShowsWhenTheCheckInFallsDue() async throws {
        let clock = clock
        let scheduler = InMemoryNotificationScheduler(now: { clock.date })
        let prompts = CheckInTimer.Prompts(
            reminders: ReminderSchedule(notifier: Notifier(scheduler: scheduler, now: { clock.date })),
            due: NotificationContent(title: "Time to check in"),
            warning: NotificationContent(title: "Check in now"),
            warningLead: .seconds(3600)
        )
        let timer = makeTimer(prompts: prompts)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-in.warning" }?.trigger == .date(at(3600))
        })
    }
}

// MARK: - The next launch, and a data wipe

extension CheckInTimerTests {
    @Test func aCheckInMissedWhileTheAppWasntRunningIsCaughtUpAtTheNextLaunch() async throws {
        var first: CheckInTimer? = makeTimer(store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        first = nil

        clock.advance(by: .seconds(2 * 3600))
        source.report(sampleLocation(at: clock.date))
        let second = makeTimer(store: store)
        #expect(second.plan == Self.hourly)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn] })
        _ = await waitForEscalation(second)
    }

    @Test func aMissedCheckInThatWentIsPickedUpAndTheCheckInSendsTheAllClear() async throws {
        var first: CheckInTimer? = makeTimer(store: store)
        let missedID: UUID
        do {
            let timer = try #require(first)
            try await escalate(timer)
            guard case .escalated(let missed) = await waitForEscalation(timer) else { return }
            missedID = missed.id
        }
        first = nil

        // The device's last location is old by the next launch, so no update goes before the check-in.
        clock.advance(by: .seconds(120))
        let second = makeTimer(store: store)
        #expect(second.state.logName == "escalated")
        #expect(second.incident?.id == missedID)
        second.checkIn()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear] })
        #expect(second.state == .waiting(due: at(4320 + 3600)))
    }

    @Test func nothingIsKeptOnceThePlanIsOverAndEverythingWent() async throws {
        let timer = makeTimer(store: store)
        try timer.start(CheckInTimer.Plan(schedule: .once(after: .seconds(60))), alerting: [.sam])
        #expect(store.load("safety.check-ins") != nil)
        timer.checkIn()
        #expect(store.load("safety.check-ins") == nil)
        #expect(makeTimer(store: store).state == .idle)
    }

    @Test func aDataWipeForgetsTheCheckInsWithoutSendingTheAllClear() async throws {
        let clock = clock
        let scheduler = InMemoryNotificationScheduler(now: { clock.date })
        let prompts = CheckInTimer.Prompts(
            reminders: ReminderSchedule(notifier: Notifier(scheduler: scheduler, now: { clock.date })),
            due: NotificationContent(title: "Time to check in")
        )
        let timer = makeTimer(prompts: prompts, store: store)
        try await escalate(timer)
        _ = await waitForEscalation(timer)

        var registry = Registry()
        timer.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(timer.state == .idle)
        #expect(timer.incident == nil)
        #expect(timer.plan == nil)
        #expect(store.load("safety.check-ins") == nil)
        #expect(scheduler.pending.isEmpty)
        clock.advance(by: .seconds(5 * 3600))
        await settle()
        #expect(sender.delivered.map(\.alert.kind) == [.missedCheckIn])
    }
}
