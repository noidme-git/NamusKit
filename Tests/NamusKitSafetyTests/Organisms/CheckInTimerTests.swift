import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// Check-ins fall due on schedule, escalate to the recipients once their grace runs out, end with an all-clear when
/// the person checks in, can be snoozed and stopped, prompt the person ahead of time, and pick up at the next launch.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CheckInTimerTests {
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    let store = InMemoryFileStore()

    /// A check-in every hour, with ten minutes' grace.
    static let hourly = CheckInTimer.Plan(schedule: .every(.seconds(3600)), gracePeriod: .seconds(600))

    func makeTimer(
        policy: AlertPolicy = .testing,
        prompts: CheckInTimer.Prompts? = nil,
        escalations: (any EscalationScheduler)? = nil,
        store: (any FileStore)? = nil,
        path: String = "check-ins",
        sender: FakeAlertSender? = nil,
        randomUnit: @escaping @Sendable () -> Double = { 0 },
        log: Log = .disabled
    ) -> CheckInTimer {
        let clock = clock
        return CheckInTimer(
            sender: sender ?? self.sender,
            locator: Locator(source: source, clock: clock, now: { clock.date }),
            policy: policy,
            prompts: prompts,
            escalations: escalations,
            store: store,
            path: path,
            clock: clock,
            now: { clock.date },
            calendar: CheckInPlanTests.utc,
            randomUnit: randomUnit,
            log: log
        )
    }

    /// The date `seconds` after the clock's start.
    func at(_ seconds: Double) -> Date {
        testStartDate.addingTimeInterval(seconds)
    }

    /// Moves the clock on by `seconds`, once the timer is waiting on it.
    func pass(_ seconds: Double) async {
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(seconds))
    }

    /// Runs `timer` on the hourly plan until its first check-in escalates, with the device somewhere it can say.
    func escalate(_ timer: CheckInTimer, alerting recipients: [Recipient] = [.sam]) async throws {
        try timer.start(Self.hourly, alerting: recipients)
        await pass(3600)
        #expect(await eventually { timer.state == .due(since: at(3600), escalatesAt: at(4200)) })
        source.report(sampleLocation(at: at(4200)))
        await pass(600)
        // Accepted, as the timer knows: a launch after this sends nothing again.
        #expect(await eventually { timer.incident?.deliveries.allSatisfy(\.status.isAccepted) == true })
        #expect(sender.delivered.count == recipients.count)
    }
}

// MARK: - Falling due and escalating

extension CheckInTimerTests {
    @Test func aMissedCheckInGoesToTheRecipientsOnceItsGraceRunsOut() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam, .ana])
        #expect(timer.state == .waiting(due: at(3600)))
        #expect(timer.plan == Self.hourly)
        #expect(timer.recipients == [.sam, .ana])

        await pass(3599)
        await settle()
        #expect(timer.state == .waiting(due: at(3600)))
        clock.advance(by: .seconds(1))
        #expect(await eventually { timer.state == .due(since: at(3600), escalatesAt: at(4200)) })
        await settle()
        #expect(sender.attempts.isEmpty)

        let location = sampleLocation(at: at(4200))
        source.report(location)
        await pass(600)
        #expect(await eventually { sender.delivered.count == 2 })
        #expect(sender.delivered.allSatisfy { $0.alert.kind == .missedCheckIn && $0.alert.location == location })
        #expect(await eventually { timer.state.logName == "escalated" })
        guard case .escalated(let incident) = timer.state else { return }
        #expect(incident.kind == .missedCheckIn)
        #expect(incident.isOngoing)
        #expect(incident.recipients == [.sam, .ana])
        #expect(timer.incident?.id == incident.id)
    }

    @Test func checkingInWhenDueMovesOnToTheNextOne() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        #expect(await eventually { timer.state == .due(since: at(3600), escalatesAt: at(4200)) })
        clock.advance(by: .seconds(300))

        timer.checkIn()
        #expect(timer.state == .waiting(due: at(3900 + 3600)))
        #expect(timer.lastCheckInDate == at(3900))
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.attempts.isEmpty)
    }

    @Test func checkingInAsTheCheckInFallsDueCountsForItAndNothingGoes() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await clock.waitForSleepers(count: 1)

        // The check-in falls due, and the person checks in before the timer can act on it.
        clock.advance(by: .seconds(3600))
        timer.checkIn()
        #expect(timer.state == .waiting(due: at(7200)))
        await settle()
        #expect(timer.state == .waiting(due: at(7200)))

        // The next one falls due an interval later, with its full grace, and nothing went before.
        await pass(3600)
        #expect(await eventually { timer.state == .due(since: at(7200), escalatesAt: at(7800)) })
        await settle()
        #expect(sender.attempts.isEmpty)
    }

    @Test func checkingInAfterTheMissedOneWasRaisedSendsItAndThenTheAllClear() async throws {
        sender.failAlways(.sam)
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        source.report(sampleLocation(at: at(4200)))
        await pass(600)
        #expect(await eventually {
            guard case .retrying? = timer.incident?.deliveries.first?.status else { return false }
            return true
        })

        // The person checks in while the missed check-in waits to be tried again: it goes, then the all-clear.
        sender.recover(.sam)
        timer.checkIn()
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(2))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear] })
    }

    @Test func checkingInEarlyPutsTheNextOneOff() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(1800)
        timer.checkIn()
        #expect(timer.state == .waiting(due: at(1800 + 3600)))
        await pass(3600)
        #expect(await eventually { timer.state == .due(since: at(5400), escalatesAt: at(6000)) })
    }

    @Test func checkingInOnAOneOffPlanEndsIt() async throws {
        let timer = makeTimer()
        try timer.start(CheckInTimer.Plan(schedule: .once(after: .seconds(1800))), alerting: [.sam])
        await pass(600)
        timer.checkIn()
        #expect(timer.state == .idle)
        #expect(timer.plan == nil)
        clock.advance(by: .seconds(7200))
        await settle()
        #expect(sender.attempts.isEmpty)
        timer.checkIn()
        #expect(timer.state == .idle)
    }

    @Test func checkingInAfterItWentSendsTheAllClear() async throws {
        let timer = makeTimer()
        try await escalate(timer, alerting: [.sam, .ana])
        guard case .escalated(let missed) = await waitForEscalation(timer) else { return }

        timer.checkIn()
        #expect(timer.state == .waiting(due: at(4200 + 3600)))
        #expect(timer.incident?.id == missed.id)
        #expect(timer.incident?.endDate == at(4200))
        #expect(await eventually {
            sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear]
                && sender.kinds(deliveredTo: .ana) == [.missedCheckIn, .allClear]
        })
        #expect(await eventually { timer.incident?.deliveries.allSatisfy { $0.alertKind == .allClear } == true })
        #expect(sender.alerts(deliveredTo: .sam).allSatisfy { $0.incidentID == missed.id })
    }

    @Test func checkingInAsTheMissedOneWaitsForALocationStopsItGoing() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        await pass(600)
        // No location yet: it waits up to 10 seconds for one.
        await clock.waitForSleepers(count: 1)
        timer.checkIn()
        #expect(timer.state == .waiting(due: at(4200 + 3600)))
        clock.advance(by: .seconds(10))
        source.report(sampleLocation(at: clock.date))
        await settle()
        #expect(sender.attempts.isEmpty)
    }

    @Test func onACalendarAnEarlyCheckInCountsOnlyNearTheTime() async throws {
        let timer = makeTimer()
        let mornings = CheckInTimer.Plan(
            schedule: .calendar(matching: DateComponents(hour: 9)),
            gracePeriod: .seconds(600)
        )
        try timer.start(mornings, alerting: [.sam])
        #expect(timer.state == .waiting(due: at(9 * 3600)))

        await pass(7 * 3600)
        timer.checkIn()
        #expect(timer.state == .waiting(due: at(9 * 3600)))
        #expect(timer.lastCheckInDate == at(7 * 3600))

        await pass(1.5 * 3600)
        timer.checkIn()
        #expect(timer.state == .waiting(due: at(33 * 3600)))
    }

    /// Waits until `timer` has escalated, and returns its state.
    func waitForEscalation(_ timer: CheckInTimer) async -> CheckInTimer.State {
        #expect(await eventually { timer.state.logName == "escalated" })
        return timer.state
    }
}

// MARK: - Snoozing, stopping and starting

extension CheckInTimerTests {
    @Test func snoozingADueCheckInAsksAgainLaterWithItsFullGrace() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        #expect(await eventually { timer.state == .due(since: at(3600), escalatesAt: at(4200)) })
        clock.advance(by: .seconds(120))

        try timer.snooze(for: .seconds(900))
        #expect(timer.state == .waiting(due: at(3720 + 900)))
        await pass(900)
        #expect(await eventually { timer.state == .due(since: at(4620), escalatesAt: at(5220)) })
    }

    @Test func snoozingAWaitingCheckInPutsItOff() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        try timer.snooze(for: .seconds(300))
        #expect(timer.state == .waiting(due: at(3900)))
    }

    @Test func snoozingIsTurnedDownWhenItCantApply() async throws {
        let timer = makeTimer()
        #expect(throws: SafetyError.notRunning) { try timer.snooze(for: .seconds(60)) }
        try timer.start(Self.hourly, alerting: [.sam])
        #expect(throws: SafetyError.invalidDuration) { try timer.snooze(for: .zero) }

        timer.stop()
        try await escalate(timer)
        _ = await waitForEscalation(timer)
        #expect(throws: SafetyError.alreadyEscalated) { try timer.snooze(for: .seconds(60)) }
    }

    @Test func snoozingAsTheMissedOneWaitsForALocationStopsItGoing() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(3600)
        await pass(600)
        await clock.waitForSleepers(count: 1)
        try timer.snooze(for: .seconds(300))
        clock.advance(by: .seconds(10))
        await settle()
        #expect(sender.attempts.isEmpty)
        #expect(timer.state == .waiting(due: at(4200 + 300)))
    }

    @Test func stoppingEndsTheCheckIns() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        timer.stop()
        #expect(timer.state == .idle)
        #expect(timer.plan == nil)
        clock.advance(by: .seconds(5 * 3600))
        await settle()
        #expect(sender.attempts.isEmpty)
        timer.stop()
    }

    @Test func stoppingAfterAMissedCheckInWentLeavesItOpenUntilTheCheckIn() async throws {
        let timer = makeTimer()
        try await escalate(timer)
        _ = await waitForEscalation(timer)

        timer.stop()
        #expect(timer.plan == nil)
        #expect(timer.state.logName == "escalated")
        timer.checkIn()
        #expect(timer.state == .idle)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.missedCheckIn, .allClear] })
    }

    @Test func startingIsCheckedFirst() async throws {
        let timer = makeTimer()
        #expect(throws: SafetyError.noRecipients) { try timer.start(Self.hourly, alerting: []) }
        #expect(throws: SafetyError.invalidDuration) {
            try timer.start(CheckInTimer.Plan(schedule: .every(.zero)), alerting: [.sam])
        }
        #expect(throws: SafetyError.invalidSchedule) {
            try timer.start(CheckInTimer.Plan(schedule: .calendar(matching: DateComponents())), alerting: [.sam])
        }
        #expect(timer.state == .idle)

        try await escalate(timer)
        _ = await waitForEscalation(timer)
        #expect(throws: SafetyError.alreadyEscalated) { try timer.start(Self.hourly, alerting: [.sam]) }
    }

    @Test func startingAgainReplacesThePlan() async throws {
        let timer = makeTimer()
        try timer.start(Self.hourly, alerting: [.sam])
        await pass(600)
        try timer.start(CheckInTimer.Plan(schedule: .once(after: .seconds(60))), alerting: [.ana, .ana])
        #expect(timer.state == .waiting(due: at(660)))
        #expect(timer.recipients == [.ana])
        await pass(60)
        #expect(await eventually { timer.state == .due(since: at(660), escalatesAt: at(660 + 900)) })
    }
}
