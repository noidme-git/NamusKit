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
        try store.save(damagedFile("not check-ins"), to: "check-ins")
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

// MARK: - A launch before the first unlock

extension CheckInTimerTests {
    @Test func checkInsKeptThatCantBeReadYetAreLeftAsTheyAreAndPickedUpOnceTheyCanBe() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        let server = FakeEscalationScheduler()
        var first: CheckInTimer? = makeTimer(prompts: makePrompts(scheduler), escalations: server, store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 && server.held.count == 1 })
        first = nil
        let kept = try #require(try store.load("check-ins"))

        // Woken in the background before the first unlock: the protected file can't be read.
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let early = makeTimer(prompts: makePrompts(scheduler), escalations: server, store: locked)
        await settle()
        #expect(early.state == .idle)
        #expect(scheduler.pending.count == 2)
        #expect(server.calls == ["schedule"])

        // Nothing replaces what was kept, nor touches the prompts or the scheduler.
        #expect(throws: SafetyError.storeUnavailable) { try early.start(Self.hourly, alerting: [.ana]) }
        #expect(throws: SafetyError.storeUnavailable) { try early.snooze(for: .seconds(60)) }
        early.checkIn()
        early.stop()
        early.retry()
        early.reload()
        await settle()
        #expect(try store.load("check-ins") == kept)
        #expect(scheduler.pending.count == 2)
        #expect(server.calls == ["schedule"])

        // Once it can be read, a launch picks the plan up, and so does the timer already made.
        locked.stopFailing()
        #expect(makeTimer(store: locked).plan == Self.hourly)
        early.reload()
        #expect(early.plan == Self.hourly)
        #expect(early.recipients == [.sam])
        #expect(early.state == .waiting(due: at(3600)))
        await settle()
        #expect(server.calls == ["schedule"])
        #expect(scheduler.pending.count == 2)
        try early.snooze(for: .seconds(300))
        #expect(await eventually { server.held.map(\.date) == [at(3900 + 610)] })
    }

    @Test func aMethodCalledOnceTheKeptCheckInsCanBeReadPicksThemUpFirst() async throws {
        var first: CheckInTimer? = makeTimer(store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        first = nil

        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let early = makeTimer(store: locked)
        locked.stopFailing()
        // The person snoozes the check-in kept, not one the timer never knew of.
        try early.snooze(for: .seconds(300))
        #expect(early.state == .waiting(due: at(3600 + 300)))
    }

    @Test func aDataWipeWhileTheKeptCheckInsCantBeReadFailsSoItRunsAgain() async throws {
        let server = FakeEscalationScheduler()
        var first: CheckInTimer? = makeTimer(escalations: server, store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })
        first = nil

        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let early = makeTimer(escalations: server, store: locked)
        var registry = Registry()
        early.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete == false)
        #expect(report.failures.first?.error as? SafetyError == .storeUnavailable)
        #expect(wipe.isPending)
        #expect(server.held.count == 1)
        #expect(try store.load("check-ins") != nil)

        locked.stopFailing()
        #expect(await wipe.resume().isComplete)
        #expect(server.held.isEmpty)
        #expect(try store.load("check-ins") == nil)
    }
}

// MARK: - Check-ins a newer version kept

extension CheckInTimerTests {
    /// Check-ins as a newer version of the kit keeps them, in a form this version doesn't read, as after the app went
    /// back to an older version. A wipe forgets them unread unless the timer has an escalation scheduler; what can't
    /// be read yet, before the device's first unlock, it always waits for.
    static let keptByNewerVersion = Data([2]) + Data("{}".utf8)

    @Test func checkInsANewerVersionKeptTurnChangesDownUntilAVersionThatReadsThemRuns() throws {
        try store.save(Self.keptByNewerVersion, to: "check-ins")
        let timer = makeTimer(store: store)

        #expect(throws: SafetyError.storeFromNewerVersion) { try timer.start(Self.hourly, alerting: [.ana]) }
        #expect(throws: SafetyError.storeFromNewerVersion) { try timer.snooze(for: .seconds(60)) }
        timer.reload()
        #expect(throws: SafetyError.storeFromNewerVersion) { try timer.start(Self.hourly, alerting: [.ana]) }
        #expect(try store.load("check-ins") == Self.keptByNewerVersion)
    }

    @Test func checkInsFoundNewerOnceTheyCanBeReadSaySo() throws {
        try store.save(Self.keptByNewerVersion, to: "check-ins")
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let timer = makeTimer(store: locked)
        #expect(throws: SafetyError.storeUnavailable) { try timer.start(Self.hourly, alerting: [.ana]) }

        locked.stopFailing()
        #expect(throws: SafetyError.storeFromNewerVersion) { try timer.start(Self.hourly, alerting: [.ana]) }
    }

    /// Without an escalation scheduler, what a newer version kept names nothing held anywhere else, and the prompts
    /// have identifiers of their own: the wipe forgets it all unread, rather than waiting for the person to update.
    @Test func aDataWipeWithoutAnEscalationSchedulerForgetsCheckInsANewerVersionKept() async throws {
        let scheduler = InMemoryNotificationScheduler(now: { [clock] in clock.date })
        var first: CheckInTimer? = makeTimer(prompts: makePrompts(scheduler), store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { scheduler.pending.count == 2 })
        first = nil
        try store.save(Self.keptByNewerVersion, to: "check-ins")

        let timer = makeTimer(prompts: makePrompts(scheduler), store: store)
        var registry = Registry()
        timer.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        #expect(await wipe.run().isComplete)
        #expect(try store.load("check-ins") == nil)
        #expect(scheduler.pending.isEmpty)
        try timer.start(Self.hourly, alerting: [.ana])
        #expect(timer.state == .waiting(due: at(3600)))
    }

    /// With an escalation scheduler, what a newer version kept may name a missed check-in the scheduler holds, which
    /// only a version that reads it can remove: the wipe stays pending, for the reason the app can tell the person.
    @Test func aDataWipeLeavesCheckInsANewerVersionKeptForAVersionThatReadsThem() async throws {
        try store.save(Self.keptByNewerVersion, to: "check-ins")
        let timer = makeTimer(escalations: FakeEscalationScheduler(), store: store)
        var registry = Registry()
        timer.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        let report = await wipe.run()
        #expect(report.failures.first?.error as? SafetyError == .storeFromNewerVersion)
        #expect(wipe.isPending)
        #expect(try store.load("check-ins") == Self.keptByNewerVersion)
    }
}
