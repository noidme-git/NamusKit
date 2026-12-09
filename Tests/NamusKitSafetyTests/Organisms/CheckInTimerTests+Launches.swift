import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - Prompts

extension CheckInTimerTests {
    /// Prompts scheduled through a notifier over `scheduler`, with a warning.
    func makePrompts(
        _ scheduler: InMemoryNotificationScheduler,
        warningLead: Duration = .seconds(300)
    ) -> CheckInTimer.Prompts {
        let clock = clock
        return CheckInTimer.Prompts(
            reminders: Reminders(notifier: Notifier(scheduler: scheduler, clock: clock, now: { clock.date })),
            due: NotificationContent(title: "Time to check in"),
            warning: NotificationContent(title: "Check in now"),
            warningLead: warningLead
        )
    }

    @Test func promptsAreScheduledAheadAndFollowTheCheckIns() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let timer = makeTimer(prompts: makePrompts(scheduler))

        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        #expect(scheduler.pending.first { $0.id == "safety.check-ins.due" }?.trigger == .date(at(3600)))
        #expect(scheduler.pending.first { $0.id == "safety.check-ins.warning" }?.trigger == .date(at(3600 + 300)))

        await pass(1200)
        timer.checkIn()
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-ins.due" }?.trigger == .date(at(1200 + 3600))
        })
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-ins.warning" }?.trigger == .date(at(1200 + 3600 + 300))
        })

        timer.stop()
        #expect(await eventually { scheduler.pending.isEmpty })
    }

    @Test func aWarningLeadLongerThanTheGraceShowsWhenTheCheckInFallsDue() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let timer = makeTimer(prompts: makePrompts(scheduler, warningLead: .seconds(3600)))
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually {
            scheduler.pending.first { $0.id == "safety.check-ins.warning" }?.trigger == .date(at(3600))
        })
    }

    @Test func timersWithPathsOfTheirOwnKeepTheirPromptsApart() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let walk = makeTimer(prompts: makePrompts(scheduler), path: "walk-home")
        let daily = makeTimer(prompts: makePrompts(scheduler), path: "daily")

        try walk.start(CheckInTimer.Plan(schedule: .once(after: .seconds(1800))), alerting: [.sam])
        try daily.start(Self.hourly, alerting: [.ana])
        let all: Set = ["safety.walk-home.due", "safety.walk-home.warning", "safety.daily.due", "safety.daily.warning"]
        #expect(await eventually { Set(scheduler.pending.map(\.id)) == all })

        walk.stop()
        #expect(await eventually { Set(scheduler.pending.map(\.id)) == ["safety.daily.due", "safety.daily.warning"] })
    }

    @Test func promptsLeftByARunThatKeptNothingAreRemovedAtLaunch() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })

        // A run with no store leaves its prompts with the system.
        var first: CheckInTimer? = makeTimer(prompts: makePrompts(scheduler))
        try first?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        first = nil
        #expect(scheduler.pending.count == 2)

        let second = makeTimer(prompts: makePrompts(scheduler))
        #expect(await eventually { scheduler.pending.isEmpty })
        #expect(second.state == .idle)

        // So does a run whose record can't be read now, which is forgotten.
        var third: CheckInTimer? = makeTimer(prompts: makePrompts(scheduler), store: store)
        try third?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        third = nil
        try store.save(Data("not check-ins".utf8), to: "check-ins")
        _ = makeTimer(prompts: makePrompts(scheduler), store: store)
        #expect(await eventually { scheduler.pending.isEmpty })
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

    @Test func aMissedCheckInWaitingForALocationWhenTheAppStopsGoesAtOnceAtTheNextLaunch() async throws {
        var first: CheckInTimer? = makeTimer(store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        await pass(600)
        // No location yet: the missed check-in waits up to 10 seconds for one, and the app stops.
        await clock.waitForSleepers(count: 2)
        #expect(first?.state.logName == "due")
        first = nil

        let second = makeTimer(store: store)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn] })
        #expect(sender.delivered[0].alert.location == nil)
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
        #expect(try store.load("check-ins") != nil)
        timer.checkIn()
        #expect(try store.load("check-ins") == nil)
        #expect(makeTimer(store: store).state == .idle)
    }

    @Test func aDataWipeForgetsTheCheckInsWithoutSendingTheAllClear() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let timer = makeTimer(prompts: makePrompts(scheduler), store: store)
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
        #expect(try store.load("check-ins") == nil)
        #expect(scheduler.pending.isEmpty)
        clock.advance(by: .seconds(5 * 3600))
        await settle()
        #expect(sender.delivered.map(\.alert.kind) == [.missedCheckIn])
    }
}
