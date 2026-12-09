import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - The escalation scheduler

extension CheckInTimerTests {
    @Test func theNextMissedCheckInIsHandedToTheSchedulerAheadAndFollowsTheCheckIns() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server)
        try timer.start(Self.hourly, alerting: [.sam, .ana])

        // Due in an hour, its grace runs out ten minutes later, and the wait for a location ten seconds after that.
        #expect(await eventually { server.held.map(\.date) == [at(4210)] })
        let held = try #require(server.held.first)
        #expect(held.alert.kind == .missedCheckIn)
        #expect(held.alert.date == at(4210))
        #expect(held.alert.location == nil)
        #expect(held.recipients == [.sam, .ana])

        try timer.snooze(for: .seconds(300))
        #expect(await eventually { server.held.map(\.date) == [at(4510)] })
        #expect(server.held.first?.alert.id == held.alert.id)

        await pass(1800)
        timer.checkIn()
        #expect(await eventually { server.held.map(\.date) == [at(1800 + 3600 + 610)] })
        #expect(server.held.first?.alert.incidentID == held.alert.incidentID)

        timer.stop()
        #expect(await eventually { server.held.isEmpty })
        #expect(server.calls == ["schedule", "schedule", "schedule", "remove"])
    }

    @Test func theMissedCheckInTheTimerSendsIsTheOneTheSchedulerHoldsAndTheNextHasItsOwn() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server)
        try await escalate(timer)
        guard case .escalated(let missed) = await waitForEscalation(timer) else { return }
        let held = try #require(server.held.first)
        #expect(sender.delivered[0].alert.id == held.alert.id)
        #expect(missed.id == held.alert.incidentID)

        // Once it has gone, what the scheduler holds stays until the person checks in.
        await settle()
        #expect(server.calls == ["schedule"])
        timer.checkIn()
        // One read of what the scheduler holds: the old one removed and the next scheduled, never a moment between.
        #expect(await eventually { server.held.map(\.date) == [at(4200 + 3600 + 610)] })
        #expect(server.calls == ["schedule", "remove", "schedule"])
        let next = try #require(server.held.first)
        #expect(next.alert.incidentID != missed.id)
    }

    @Test func aSchedulerThatCantBeReachedIsTriedAgain() async throws {
        let server = FakeEscalationScheduler()
        server.fail(times: 1)
        let timer = makeTimer(escalations: server)
        try timer.start(Self.hourly, alerting: [.sam])

        // The check-in's own timer, and the retry 2 seconds on.
        await clock.waitForSleepers(count: 2)
        #expect(server.held.isEmpty)
        clock.advance(by: .seconds(2))
        #expect(await eventually { server.held.map(\.date) == [at(4210)] })
        #expect(server.calls == ["schedule", "schedule"])
    }

    @Test func whatTheSchedulerHoldsIsKeptForTheNextLaunch() async throws {
        let server = FakeEscalationScheduler()
        var first: CheckInTimer? = makeTimer(escalations: server, store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        // Held, as the timer knows.
        #expect(await eventually { first?.scheduledEscalation != nil })
        #expect(server.held.count == 1)
        first = nil

        // The next launch knows it's held, and doesn't hand it over again; stopping removes it.
        let second = makeTimer(escalations: server, store: store)
        await settle()
        #expect(server.calls == ["schedule"])
        second.stop()
        #expect(await eventually { server.held.isEmpty })
        #expect(await eventually { (try? store.load("check-ins")) == nil })
    }

    @Test func aDataWipeRemovesWhatTheSchedulerHolds() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server, store: store)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })

        var registry = Registry()
        timer.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(server.held.isEmpty)
        #expect(try store.load("check-ins") == nil)
    }
}
