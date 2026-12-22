import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Notifications removed while they are on their way", .timeLimit(.minutes(1)))
struct NotifierInFlightTests {
    let date = TestDate()
    /// Where the notifiers write, which tells a test when a notification waits for an earlier one.
    let sink = InMemoryLogSink()

    /// The notifiers' log: every level, so the debug entry for a notification that waits is written.
    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug)
    }

    func makeScheduler() -> InMemoryNotificationScheduler {
        InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
    }

    @Test func aNotificationRemovedWhileItsBeingScheduledDoesNotAppear() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler)
        let scheduling = Task { try await notifier.schedule(.message(), id: "m1") }
        await scheduler.waitForHeldAdditions(1)

        await notifier.removeAll()
        scheduler.letAdditionsThrough()
        _ = try await scheduling.value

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
        _ = try await first.value
        _ = try await second.value

        #expect(scheduler.inner.delivered.map(\.id) == ["m2"])
    }

    @Test func aNotificationScheduledAgainAfterItWasRemovedStays() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler, log: log)
        let removed = Task { try await notifier.schedule(.message("Before"), id: "m1") }
        await scheduler.waitForHeldAdditions(1)
        await notifier.removeAll()
        let again = Task { try await notifier.schedule(.message("After"), id: "m1") }
        #expect(await sink.waitForQueuedAdditions(1))

        scheduler.letAdditionsThrough()
        _ = try await removed.value
        _ = try await again.value

        #expect(scheduler.inner.delivered.map(\.content.body) == ["After"])
    }

    @Test func notificationsWithOneIdentifierLandInTheOrderTheyWereScheduled() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler, log: log)
        let first = Task { try await notifier.schedule(.message("One"), id: "x") }
        await scheduler.waitForHeldAdditions(1)
        let second = Task { try await notifier.schedule(.message("Two"), id: "x") }
        #expect(await sink.waitForQueuedAdditions(1))

        scheduler.letAdditionsThrough()
        _ = try await first.value
        _ = try await second.value

        #expect(scheduler.inner.delivered.map(\.content.body) == ["Two"])
    }

    /// Two notifications with one identifier on their way when it's removed: neither appears, whichever lands first.
    @Test func removingAnIdentifierTakesDownEveryAdditionOfItOnItsWay() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler, log: log)
        let first = Task { try await notifier.schedule(.message("One"), id: "x") }
        await scheduler.waitForHeldAdditions(1)
        let second = Task { try await notifier.schedule(.message("Two"), id: "x") }
        #expect(await sink.waitForQueuedAdditions(1))

        await notifier.remove(["x"])
        scheduler.letAdditionsThrough()
        _ = try await first.value
        _ = try await second.value

        #expect(scheduler.inner.delivered.isEmpty)
        #expect(scheduler.inner.pending.isEmpty)
    }

    /// A date that has passed delivers at once, so clearing its thread takes it down even while it's on its way.
    @Test func clearingAThreadTakesDownAPastDateOnItsWay() async throws {
        let scheduler = TestScheduler(isHolding: true, inner: makeScheduler())
        let notifier = Notifier(scheduler: scheduler, now: date.clock)
        let late = Task {
            try await notifier.schedule(.message("Late"), id: "late", trigger: .date(date.now - 60))
        }
        await scheduler.waitForHeldAdditions(1)

        await notifier.removeDelivered(inThread: "chat-7")
        scheduler.letAdditionsThrough()
        _ = try await late.value

        #expect(scheduler.inner.delivered.isEmpty)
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
        _ = try await message.value
        _ = try await elsewhere.value
        _ = try await reminder.value

        #expect(scheduler.inner.delivered.map(\.id) == ["m2"])
        #expect(scheduler.inner.pending.map(\.id) == ["r1"])
    }
}
