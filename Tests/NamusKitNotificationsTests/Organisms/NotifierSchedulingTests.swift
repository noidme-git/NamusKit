import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Scheduling through a notifier")
struct NotifierSchedulingTests {
    let date = TestDate()

    func makeScheduler() -> InMemoryNotificationScheduler {
        InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
    }

    @Test func aNotificationDueAtOnceIsDeliveredWithItsContent() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        try await notifier.schedule(.message(), id: "m1")

        #expect(scheduler.delivered == [DeliveredNotification(id: "m1", content: .message(), date: date.now)])
        #expect(scheduler.pending.isEmpty)
    }

    @Test func aLaterNotificationWaitsWithItsTrigger() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let reminder = NotificationContent(title: "Stand-up", body: "In five minutes")

        try await notifier.schedule(reminder, id: "standup", trigger: .after(.seconds(300)))

        // Read back as the system reads it: as the date it delivers at.
        let expected = NotificationRequest(id: "standup", content: reminder, trigger: .date(date.now + 300))
        #expect(scheduler.pending == [expected])
        #expect(scheduler.delivered.isEmpty)
        #expect(await notifier.pendingRequests().map(\.id) == ["standup"])
    }

    @Test func schedulingTheSameIdentifierReplacesTheNotification() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        try await notifier.schedule(.message("Lunch?"), id: "m1")
        try await notifier.schedule(.message("Lunch at one?"), id: "m1")
        try await notifier.schedule(.message("Later"), id: "later", trigger: .after(.seconds(60)))
        try await notifier.schedule(.message("Later still"), id: "later", trigger: .after(.seconds(120)))

        #expect(scheduler.delivered.map(\.content.body) == ["Lunch at one?"])
        #expect(scheduler.pending.map(\.content.body) == ["Later still"])
    }

    @Test(arguments: [
        NotificationTrigger.after(.zero),
        .after(.seconds(-5)),
        .date(Date(timeIntervalSince1970: 1_700_000_000))
    ])
    func aTriggerAlreadyDueDeliversAtOnce(trigger: NotificationTrigger) async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        try await notifier.schedule(.message(), id: "m1", trigger: trigger)

        #expect(scheduler.delivered.map(\.id) == ["m1"])
        #expect(scheduler.pending.isEmpty)
    }

    @Test func contentWithNothingToShowIsRefused() async throws {
        let notifier = Notifier(scheduler: makeScheduler())

        await #expect(throws: NotificationError.emptyContent) {
            try await notifier.schedule(NotificationContent(sound: .default, badge: 3), id: "m1")
        }
    }

    @Test(arguments: [
        NotificationTrigger.after(.seconds(59), repeats: true),
        .after(.zero, repeats: true),
        .calendar(matching: DateComponents(), repeats: true),
        .calendar(matching: DateComponents(calendar: Calendar(identifier: .gregorian)))
    ])
    func aTriggerThatCanNeverFireIsRefused(trigger: NotificationTrigger) async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        await #expect(throws: NotificationError.invalidTrigger) {
            try await notifier.schedule(.message(), id: "m1", trigger: trigger)
        }
        #expect(scheduler.pending.isEmpty)
        #expect(scheduler.delivered.isEmpty)
    }

    @Test func aRepeatingTriggerOfAMinuteOrMoreIsScheduled() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        try await notifier.schedule(.message(), id: "every-minute", trigger: .after(.seconds(60), repeats: true))
        try await notifier.schedule(
            .message(),
            id: "daily",
            trigger: .calendar(matching: DateComponents(hour: 9, minute: 30), repeats: true)
        )

        #expect(scheduler.pending.map(\.id) == ["every-minute", "daily"])
    }

    @Test func aRefusalFromTheSystemIsThrown() async throws {
        let scheduler = makeScheduler()
        scheduler.failure = .notAllowed
        let notifier = Notifier(scheduler: scheduler)

        await #expect(throws: NotificationError.notAllowed) {
            try await notifier.schedule(.message(), id: "m1")
        }
    }

    // MARK: Removing

    @Test func removingByIdentifierTakesDownScheduledAndDeliveredOnes() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        try await notifier.schedule(.message(), id: "shown")
        try await notifier.schedule(.message(), id: "kept")
        try await notifier.schedule(.message(), id: "later", trigger: .after(.seconds(600)))

        await notifier.remove(["shown", "later", "unknown"])

        #expect(scheduler.delivered.map(\.id) == ["kept"])
        #expect(scheduler.pending.isEmpty)
    }

    @Test func removingAThreadsDeliveredOnesKeepsItsLaterOnesAndOtherThreads() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        try await notifier.schedule(.message("One"), id: "m1")
        try await notifier.schedule(.message("Two"), id: "m2")
        try await notifier.schedule(.message("Elsewhere", thread: "chat-9"), id: "m3")
        try await notifier.schedule(.message("Reminder"), id: "r1", trigger: .after(.seconds(600)))

        await notifier.removeDelivered(inThread: "chat-7")

        #expect(scheduler.delivered.map(\.id) == ["m3"])
        #expect(scheduler.pending.map(\.id) == ["r1"])
    }

    @Test func removingEverythingEmptiesTheScheduler() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        try await notifier.schedule(.message(), id: "m1")
        try await notifier.schedule(.message(), id: "r1", trigger: .after(.seconds(600)))

        await notifier.removeAll()

        #expect(scheduler.delivered.isEmpty)
        #expect(scheduler.pending.isEmpty)
        #expect(await notifier.deliveredNotifications().isEmpty)
    }

    // MARK: Badge and wipe

    @Test func theBadgeIsSetAndANegativeCountRemovesIt() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)

        try await notifier.setBadgeCount(4)
        #expect(scheduler.badgeCount == 4)

        try await notifier.setBadgeCount(-2)
        #expect(scheduler.badgeCount == 0)
    }

    @Test func theWipeStepRunsFirstAndClearsTheLockScreenAndBadge() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        try await notifier.schedule(.message(), id: "m1")
        try await notifier.schedule(.message(), id: "r1", trigger: .after(.seconds(600)))
        try await notifier.setBadgeCount(3)
        var registry = Registry()
        notifier.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        #expect(steps.map(\.id) == ["notifications", "notifications.final"])
        #expect(steps.map(\.phase) == [.stop, .finish])
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(report.isComplete)
        #expect(scheduler.delivered.isEmpty)
        #expect(scheduler.pending.isEmpty)
        #expect(scheduler.badgeCount == 0)
    }

    @Test func theWipeCompletesWhenTheBadgeIsRefused() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        try await notifier.schedule(.message(), id: "m1")
        scheduler.failure = .notAllowed
        var registry = Registry()
        notifier.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(report.isComplete)
        #expect(scheduler.delivered.isEmpty)
    }

    @Test func nothingScheduledWhileTheWipeRunsSurvivesItAndSchedulingWorksAfter() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let outcome = Locked<SchedulingOutcome?>(nil)
        var registry = Registry()
        notifier.register(into: &registry)
        // A message that arrives while the wipe erases the app's data.
        registry.add(DataWipe.Step("messages") {
            outcome.set(try await notifier.schedule(.message("Arrived"), id: "m1"))
        })

        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()

        #expect(report.isComplete)
        #expect(outcome.current == .heldBack)
        #expect(scheduler.delivered.isEmpty)
        #expect(try await notifier.schedule(.message("Next"), id: "m2") == .scheduled)
        #expect(scheduler.delivered.map(\.id) == ["m2"])
    }

    // MARK: Logs

    @Test func logsCarryNoIdentifiersOrText() async throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "notifications", sink: sink, minimumLevel: .debug, redactor: Redactor())
        let scheduler = makeScheduler()
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock, log: log)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, now: date.clock, log: log)
        try mutes.mute("chat-9")

        try await notifier.schedule(.message("Secret plans"), id: "message-4242")
        try await notifier.schedule(.message("Muted plans", thread: "chat-9"), id: "message-4343")
        await notifier.removeDelivered(inThread: "chat-7")

        let text = sink.entries.map(\.message).joined(separator: "\n")
        #expect(!sink.entries.isEmpty)
        for secret in ["Secret plans", "Muted plans", "Sam", "message-4242", "message-4343", "chat-7", "chat-9"] {
            #expect(!text.contains(secret))
        }
    }
}
