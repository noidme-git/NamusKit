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

        let expected = NotificationRequest(id: "standup", content: reminder, trigger: .after(.seconds(300)))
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

    @Test func aMutedThreadSchedulesNothingUntilTheMuteEnds() async throws {
        let scheduler = makeScheduler()
        let mutes = MuteList(store: InMemoryKeyValueStore(), now: date.clock)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes)
        mutes.mute("chat-7", until: date.now.addingTimeInterval(3_600))

        try await notifier.schedule(.message("Muted"), id: "m1")
        try await notifier.schedule(.message("Other chat", thread: "chat-9"), id: "m2")
        try await notifier.schedule(.message("No thread", thread: nil), id: "m3")
        date.advance(by: 3_600)
        try await notifier.schedule(.message("After the mute"), id: "m4")

        #expect(scheduler.delivered.map(\.id) == ["m2", "m3", "m4"])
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

    // MARK: Removed while on its way

    @Test func aNotificationRemovedWhileItsBeingScheduledDoesNotAppear() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler)
        let scheduling = Task { try await notifier.schedule(.message(), id: "m1") }
        await scheduler.waitForHeldAdditions(1)

        await notifier.removeAll()
        scheduler.letAdditionsThrough()
        try await scheduling.value

        #expect(scheduler.inner.delivered.isEmpty)
        #expect(scheduler.inner.pending.isEmpty)
    }

    @Test func removingOneIdentifierWhileOthersAreOnTheirWayTakesDownOnlyIt() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler)
        let first = Task { try await notifier.schedule(.message("One"), id: "m1") }
        let second = Task { try await notifier.schedule(.message("Two"), id: "m2") }
        await scheduler.waitForHeldAdditions(2)

        await notifier.remove(["m1"])
        scheduler.letAdditionsThrough()
        try await first.value
        try await second.value

        #expect(scheduler.inner.delivered.map(\.id) == ["m2"])
    }

    @Test func aNotificationScheduledAgainAfterItWasRemovedStays() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler)
        let removed = Task { try await notifier.schedule(.message("Before"), id: "m1") }
        await scheduler.waitForHeldAdditions(1)
        await notifier.removeAll()
        let again = Task { try await notifier.schedule(.message("After"), id: "m1") }
        await scheduler.waitForHeldAdditions(2)

        scheduler.letAdditionsThrough()
        try await removed.value
        try await again.value

        #expect(scheduler.inner.delivered.map(\.id) == ["m1"])
    }

    @Test func removingAThreadTakesDownWhatsOnItsWayThereButNotLaterOnes() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler)
        let message = Task { try await notifier.schedule(.message(), id: "m1") }
        let elsewhere = Task { try await notifier.schedule(.message(thread: "chat-9"), id: "m2") }
        let reminder = Task {
            try await notifier.schedule(.message(), id: "r1", trigger: .after(.seconds(600)))
        }
        await scheduler.waitForHeldAdditions(3)

        await notifier.removeDelivered(inThread: "chat-7")
        scheduler.letAdditionsThrough()
        try await message.value
        try await elsewhere.value
        try await reminder.value

        #expect(scheduler.inner.delivered.map(\.id) == ["m2"])
        #expect(scheduler.inner.pending.map(\.id) == ["r1"])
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
        #expect(steps.map(\.id) == ["notifications"])
        #expect(steps.map(\.phase) == [.stop])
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

    // MARK: Logs

    @Test func logsCarryNoIdentifiersOrText() async throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "notifications", sink: sink, minimumLevel: .debug, redactor: Redactor())
        let scheduler = makeScheduler()
        let mutes = MuteList(store: InMemoryKeyValueStore(), now: date.clock, log: log)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, log: log)
        mutes.mute("chat-9")

        try await notifier.schedule(.message("Secret plans"), id: "message-4242")
        try await notifier.schedule(.message("Muted plans", thread: "chat-9"), id: "message-4343")
        await notifier.removeDelivered(inThread: "chat-7")

        let text = sink.entries.map(\.message).joined(separator: "\n")
        #expect(!sink.entries.isEmpty)
        for secret in ["Secret plans", "Muted plans", "Asha", "message-4242", "message-4343", "chat-7", "chat-9"] {
            #expect(!text.contains(secret))
        }
    }
}
