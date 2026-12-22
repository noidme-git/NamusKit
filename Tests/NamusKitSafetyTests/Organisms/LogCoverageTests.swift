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
/// message may show either. They drive ``SOS``, ``CheckInTimer`` and ``Reminders`` with fakes, so they sit with the
/// organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    let store = InMemoryFileStore()

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// A locator over `source`, or the test's, which writes nothing to the test's log: its lines are NamusKitPlaces'.
    func makeLocator(_ source: ScriptedLocationSource? = nil) -> Locator {
        let clock = clock
        return Locator(source: source ?? self.source, clock: clock, now: { clock.date })
    }

    func makeSOS(
        _ policy: SOS.Policy = .testing,
        store: (any FileStore)? = nil,
        source: ScriptedLocationSource? = nil
    ) -> SOS {
        let clock = clock
        return SOS(
            sender: sender,
            locator: makeLocator(source),
            policy: policy,
            store: store,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    func makeTimer(
        policy: AlertPolicy = .testing,
        prompts: CheckInTimer.Prompts? = nil,
        escalations: (any EscalationScheduler)? = nil,
        store: (any FileStore)? = nil
    ) -> CheckInTimer {
        let clock = clock
        return CheckInTimer(
            sender: sender,
            locator: makeLocator(),
            policy: policy,
            prompts: prompts,
            escalations: escalations,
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
        let notifier = Notifier(scheduler: scheduler, clock: clock, now: { clock.date })
        return CheckInTimer.Prompts(
            reminders: Reminders(notifier: notifier, log: log),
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

    /// Starts `sos`, lets it find `location`, if any, and lets the countdown run out.
    func startAndCountDown(_ sos: SOS, alerting recipients: [Recipient], at location: Location? = nil) async throws {
        try sos.start(alerting: recipients)
        await source.waitForLocationWatchers(count: 1)
        if let location {
            source.report(location)
            await source.waitForLocationWatchers(count: 0)
            await settle()
        }
        await clock.waitForSleepers(count: location == nil ? 2 : 1)
        clock.advance(by: .seconds(5))
    }
}

// MARK: - SOS

extension LogCoverageTests {
    @Test func anSOSLogsEachStepFromItsStartToItsAllClear() async throws {
        let sos = makeSOS(store: store)
        try sos.start(alerting: [.sam, .ana])
        try sos.start(alerting: [.sam])
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { sos.state.incident?.deliveries.allSatisfy(\.status.isAccepted) == true })
        sos.cancel()
        sos.skipCountdown()
        sos.retry()
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .ana) == [.sos, .allClear] })
        #expect(await eventually { (try? store.load("sos")) == nil })
        sos.stop()

        let category = "safety.sos"
        expectEntry(.info, category, "Started the SOS for 2 recipient(s), going in 5.0 seconds")
        expectEntry(.debug, category, "The SOS is ongoing already: the start does nothing")
        expectEntry(.debug, category, "Looking for the location for an incident about to be raised")
        expectEntry(.debug, category, "The SOS went from idle to countingDown")
        expectEntry(.debug, category, "Found the location")
        expectEntry(.info, category, "The SOS countdown ended: raising it")
        expectEntry(.debug, category, "with the location found")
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
        expectEntry(.info, category, "Sent allClear")
        expectEntry(.debug, category, "The SOS went from active to ended")
        expectEntry(.debug, category, "Forgot the kept SOS: nothing is left to do")
        expectEntry(.debug, category, "No SOS ongoing: the stop does nothing")
        expectNothingPersonal()
    }

    @Test func anSOSLogsFailuresRetriesAndWhatThePersonCancels() async throws {
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(
            locationUpdateInterval: nil,
            retry: .exactly(from: .seconds(1), maximumAttempts: 2)
        )))
        #expect(throws: SafetyError.noRecipients) { try sos.start(alerting: []) }
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)
        sos.cancel()
        await source.waitForLocationWatchers(count: 0)
        sender.failAlways(.sam)
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)
        source.report(here)
        await source.waitForLocationWatchers(count: 0)
        await settle()
        sos.skipCountdown()
        #expect(await eventually {
            guard case .retrying? = sos.state.incident?.deliveries.first?.status else { return false }
            return true
        })
        await pass(1)
        #expect(await eventually { sos.state.logName == "failed(notSent)" })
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
        expectEntry(.warning, category, ", failure 1: FakeAlertSender.Failure.offline")
        expectEntry(.debug, category, "again in 1.0 seconds")
        expectEntry(.error, category, "after 2 failure(s): FakeAlertSender.Failure.offline")
        expectEntry(.debug, category, "The SOS went from active to failed(notSent)")
        expectEntry(.info, category, "Trying 1 alert(s) again now")
        expectEntry(.debug, category, "The SOS went from failed(notSent) to active")
        expectEntry(.notice, category, "The SOS policy changed: countdown 3.0 seconds")
        expectEntry(.notice, category, "location exact within 10.0 seconds")
        expectEntry(.notice, category, "updates none, attempts 2")
        #expect(sink.entries.filter { $0.message.hasPrefix("The SOS policy changed") }.count == 1)
        expectNothingPersonal()
    }

    @Test func anSOSLogsHowItLooksForItsLocationAndWhenItGoesWithout() async throws {
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(locationUpdateInterval: .seconds(60), retry: .exact)))
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        await expectEntryEventually(.debug, "safety.sos", "Looking for the location again in 10.0 seconds")

        // Found on the next look: it goes at once.
        source.report(here)
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(10))
        await expectEntryEventually(.info, "safety.sos", "Sending a location update for")

        // The update a minute after the SOS went finds the same location: nothing newer goes.
        await source.waitForLocationWatchers(count: 0)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(50))
        await expectEntryEventually(.debug, "safety.sos", "No newer location for an update of")
        sos.stop()

        let category = "safety.sos"
        expectEntry(.debug, category, "Waiting up to 5.0 seconds for a location before raising sos")
        expectEntry(.notice, category, "Couldn't find the location: PlacesError.locationUnavailable")
        expectEntry(.info, category, "for 1 recipient(s), with a location: false")
        expectEntry(.debug, category, "Queued locationUpdate")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhyItGoesWithoutALocationAtOnce() async throws {
        let denied = makeSOS(source: ScriptedLocationSource(authorization: LocationAuthorization(access: .denied)))
        try denied.start(alerting: [.sam])
        await expectEntryEventually(.notice, "safety.sos", "Location isn't allowed: alerts go without it")
        await pass(5)
        #expect(await eventually { sender.delivered.count == 1 })
        denied.stop()

        let skipped = makeSOS()
        try await startAndCountDown(skipped, alerting: [.sam])
        await clock.waitForSleepers(count: 2)
        skipped.skipCountdown()
        #expect(await eventually { sender.kinds(deliveredTo: .sam).last == .sos })

        let category = "safety.sos"
        expectEntry(.notice, category, "without a location: none was found")
        expectEntry(.notice, category, "without waiting for a location")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhenAnUpdateFindsItStillLooking() async throws {
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(locationUpdateInterval: .seconds(1), retry: .exact)))
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        // The first search, for up to 10 seconds, and the update a second after the SOS went.
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(1))
        await expectEntryEventually(.debug, "safety.sos", "Still looking for the location: no new search")
        sos.stop()
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhatItKeepsPicksUpAndForgets() async throws {
        try store.save(damagedFile("not an SOS"), to: "sos")
        _ = makeSOS(store: store)
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.map(\.status.isRetrying) == [false, true] })
        first = nil

        let second = makeSOS(store: store)
        var registry = Registry()
        second.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let category = "safety.sos"
        expectEntry(.error, category, "Couldn't read what was kept for the SOS, so it's forgotten: ")
        expectEntry(.notice, category, "Picked up the SOS kept from before: active")
        expectEntry(.notice, category, "Resumed ongoing sos")
        expectEntry(.notice, category, "Resumed 1 alert(s) on their way to 1 recipient(s)")
        expectEntry(.info, category, "Forgot the SOS for a data wipe, without sending anything more")
        expectEntry(.debug, category, "The SOS went from active to idle")
        expectNothingPersonal()
    }

    @Test func anSOSLogsAKeptFileInAFormItDoesntRead() throws {
        // A newer form stays for the version that reads it; an older one no version writes now is forgotten.
        try store.save(Data([2]) + Data("{}".utf8), to: "sos")
        _ = makeSOS(store: store)
        #expect(try store.load("sos") != nil)
        try store.save(Data([0]) + Data("{}".utf8), to: "sos")
        _ = makeSOS(store: store)
        #expect(try store.load("sos") == nil)

        let category = "safety.sos"
        expectEntry(.error, category, "The SOS kept from before is in form 2, newer than this version of the kit reads")
        expectEntry(.error, category, "Couldn't read what was kept for the SOS, so it's forgotten: form 0 is no longer")
        expectNothingPersonal()
    }

    @Test func anSOSLogsWhatItsStoreCantDo() async throws {
        let files = FaultInjectingFileStore(store)
        var first: SOS? = makeSOS(store: files)
        try await startAndCountDown(try #require(first), alerting: [.sam])
        // It waits for a location as the app stops, and the next launch can't read what was kept at first.
        await clock.waitForSleepers(count: 2)
        #expect(await eventually { (try? store.load("sos")) != nil })
        first = nil
        files.fail([.load], with: CoreError.deviceLocked)
        _ = makeSOS(store: files)
        files.stopFailing()
        let second = makeSOS(store: files)
        #expect(await eventually { sender.delivered.count == 1 })

        files.fail([.save, .remove], with: CoreError.outOfSpace)
        second.stop()
        var registry = Registry()
        second.register(into: &registry)
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        let category = "safety.sos"
        expectEntry(.error, category, "Couldn't read what was kept for the SOS now; it stays as it is: ")
        expectEntry(.notice, category, "Raising sos")
        expectEntry(.notice, category, "at once: it was waiting for a location when the app stopped")
        expectEntry(.error, category, "Couldn't keep the SOS for the next launch: CoreError.outOfSpace")
        expectEntry(.error, category, "Couldn't forget the kept SOS for a data wipe: CoreError.outOfSpace")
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
        "Reminders": "safety.reminders",
        "CheckInActions": "safety.check-in-actions"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Recipient": "A value that names a person: the services log it only redacted.",
        "SafetyAlert": "A value: the services log each alert by its kind and identifier, redacted, never its place.",
        "Incident": "A value: the services log each incident by its kind and its identifier, redacted.",
        "SafetyError": "A value: the error this kit throws, which the services log by its case where they throw it.",
        "AlertPolicy": "A value: the services log it by its times and limits, without the person's details.",
        "AlertSender": "A protocol: the seam the services log every send, retry and failure through.",
        "EscalationScheduler": "A protocol: the check-in timer logs each missed check-in it hands over, and failures."
    ]
}
