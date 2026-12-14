import Foundation
import NamusKitCore
import NamusKitTesting
import Synchronization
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

    @Test func theRetrysJitterComesFromTheSourceTheTimerIsGiven() async throws {
        let server = FakeEscalationScheduler()
        server.fail(times: 1)
        let retry = SafetyAlert.RetryPolicy(
            backoff: Backoff(initialDelay: .seconds(4), maximumDelay: .seconds(60), jitter: 0.5)
        )
        let timer = makeTimer(
            policy: AlertPolicy(locationUpdateInterval: nil, retry: retry),
            escalations: server,
            randomUnit: { 1 }
        )
        try timer.start(Self.hourly, alerting: [.sam])

        // The whole jitter taken off: 4 seconds less half of them. A system random number never reaches 1.
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(2))
        #expect(await eventually { server.held.count == 1 })
    }

    @Test func aScheduleWhoseAnswerWasLostIsRemovedWhenThePersonChecksInDuringTheRetry() async throws {
        let server = FakeEscalationScheduler()
        server.loseAnswers(times: 1)
        let timer = makeTimer(escalations: server, store: store)
        try timer.start(CheckInTimer.Plan(schedule: .once(after: .seconds(1800))), alerting: [.sam])

        // The server took it, but its answer was lost: the timer waits to try again, and counts it as held.
        await clock.waitForSleepers(count: 2)
        #expect(server.held.count == 1)
        #expect(timer.heldEscalations.isEmpty == false)

        // The plan is over: what the server may hold is removed at once, without waiting out the retry.
        timer.checkIn()
        #expect(timer.state == .idle)
        #expect(await eventually { server.held.isEmpty })
        #expect(server.calls == ["schedule", "remove"])
        #expect(await eventually { timer.heldEscalations.isEmpty })
        #expect(try store.load("check-ins") == nil)
    }

    @Test func aStopWhileTheScheduleIsWithTheSchedulerRemovesItOnceItAnswers() async throws {
        let server = FakeEscalationScheduler()
        server.hold()
        let timer = makeTimer(escalations: server)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.heldCallCount == 1 })

        // The call isn't cut off, as it may reach the server all the same, and nothing else goes meanwhile.
        timer.stop()
        await settle()
        #expect(server.calls == ["schedule"])

        server.release()
        #expect(await eventually { server.calls == ["schedule", "remove"] })
        #expect(await eventually { server.held.isEmpty })
        #expect(await eventually { timer.heldEscalations.isEmpty })
    }

    @Test func theFirstMissedCheckInAfterAnEscalationIsRemovedWhenItsAnswerWasLost() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server)
        try await escalate(timer)
        guard case .escalated(let missed) = await waitForEscalation(timer) else { return }

        server.loseAnswers(times: 1)
        timer.checkIn()
        // The old one is removed, and the next reaches the server, but its answer is lost.
        #expect(await eventually { server.calls == ["schedule", "remove", "schedule"] })
        await clock.waitForSleepers(count: 2)
        let next = try #require(server.held.first)
        #expect(next.alert.incidentID != missed.id)

        timer.stop()
        #expect(await eventually { server.held.isEmpty })
        #expect(server.calls == ["schedule", "remove", "schedule", "remove"])
    }

    @Test func retryTriesASchedulerTheTimerGaveUpOnAndNothingElseDoes() async throws {
        let server = FakeEscalationScheduler()
        server.fail(times: 1)
        let timer = makeTimer(policy: .oneTry, escalations: server)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.calls == ["schedule"] })

        // The check-in falling due keeps the same missed check-in: what the timer gave up on stays given up on.
        await pass(3600)
        #expect(await eventually { timer.state.logName == "due" })
        await settle()
        #expect(server.calls == ["schedule"])

        timer.retry()
        #expect(await eventually { server.held.map(\.date) == [at(4210)] })
        #expect(server.calls == ["schedule", "schedule"])
    }

    @Test func whatTheSchedulerHoldsIsKeptForTheNextLaunch() async throws {
        let server = FakeEscalationScheduler()
        var first: CheckInTimer? = makeTimer(escalations: server, store: store)
        try first?.start(Self.hourly, alerting: [.sam])
        // Held, as the timer knows.
        #expect(await eventually { first?.heldEscalations.confirmed != nil })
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

    @Test func aScheduleThatMayHaveGoneIsRemovedAtTheNextLaunch() async throws {
        let server = FakeEscalationScheduler()
        server.loseAnswers(times: 1)
        var first: CheckInTimer? = makeTimer(escalations: server, store: store)
        try first?.start(CheckInTimer.Plan(schedule: .once(after: .seconds(1800))), alerting: [.sam])
        await clock.waitForSleepers(count: 2)

        // The plan is over, but the removal fails, and the app is closed before it's tried again.
        server.fail(times: 1)
        first?.checkIn()
        #expect(await eventually { server.calls == ["schedule", "remove"] })
        await clock.waitForSleepers(count: 1)
        first = nil
        #expect(server.held.count == 1)

        let second = makeTimer(escalations: server, store: store)
        #expect(second.state == .idle)
        #expect(await eventually { server.held.isEmpty })
        #expect(server.calls == ["schedule", "remove", "remove"])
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
        // The step waits for the first try.
        #expect(server.held.isEmpty)
        #expect(try store.load("check-ins") == nil)
    }

    @Test func aDataWipeWhoseRemovalFailsKeepsTryingAndKeepsNoOneMeanwhile() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server, store: store)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })
        server.fail(times: 1)

        var registry = Registry()
        timer.register(into: &registry)
        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()
        #expect(report.isComplete)
        #expect(timer.state == .idle)
        #expect(server.held.count == 1)
        // Only the incident is kept, for the next launch: no recipient, plan or alert.
        let data = try #require(try store.load("check-ins"))
        let kept = try #require(String(bytes: data, encoding: .utf8))
        let incident = try #require(server.held.first).alert.incidentID
        #expect(kept.contains("zebra") == false)
        #expect(kept.contains(incident.uuidString))

        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { server.held.isEmpty })
        #expect(await eventually { (try? store.load("check-ins")) == nil })
    }

    @Test func aRemovalAfterAWipeGoesOnAtTheNextLaunch() async throws {
        let server = FakeEscalationScheduler()
        var timer: CheckInTimer? = makeTimer(escalations: server, store: store)
        try timer?.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })
        server.fail(times: 1)
        var registry = Registry()
        timer?.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
        timer = nil
        #expect(server.held.count == 1)

        let next = makeTimer(escalations: server, store: store)
        #expect(next.state == .idle)
        #expect(next.plan == nil)
        #expect(await eventually { server.held.isEmpty })
        #expect(await eventually { (try? store.load("check-ins")) == nil })
    }

    @Test func theHandOffWaitsForTheSchedulerAndNoLongerThanItsLimit() async throws {
        let server = FakeEscalationScheduler()
        let timer = makeTimer(escalations: server)
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(await eventually { server.held.count == 1 })

        server.hold()
        try timer.snooze(for: .seconds(300))
        let handedOff = Flag()
        let waiting = Task {
            await timer.waitForHandOff(timeLimit: .seconds(20))
            handedOff.set()
        }
        #expect(await eventually { server.heldCallCount == 1 })
        await settle()
        #expect(handedOff.isSet == false)
        server.release()
        await waiting.value
        #expect(server.held.map(\.date) == [at(4510)])

        // A scheduler that doesn't answer holds it up only until the limit.
        server.hold()
        timer.checkIn()
        let limited = Task { await timer.waitForHandOff(timeLimit: .seconds(20)) }
        #expect(await eventually { server.heldCallCount == 1 })
        // The check-in's timer, and the limit.
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(20))
        await limited.value
        server.release()
    }
}

/// A flag one task sets and another reads.
final class Flag: Sendable {
    private let state = Mutex(false)

    /// Whether it's been set.
    var isSet: Bool {
        state.withLock { $0 }
    }

    /// Sets it.
    func set() {
        state.withLock { $0 = true }
    }
}
