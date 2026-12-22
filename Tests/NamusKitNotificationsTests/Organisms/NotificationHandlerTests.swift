import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

@Suite("Handlers for a category's events", .timeLimit(.minutes(1)))
struct NotificationHandlerTests {
    let date = TestDate()

    /// A notifier whose time limit never runs out on its own, with a message delivered as "m1".
    func makeNotifier(
        clock: ManualClock = ManualClock(),
        mutes: MuteList? = nil
    ) async throws -> (Notifier, InMemoryNotificationScheduler) {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, clock: clock)
        try await notifier.schedule(.message(), id: "m1")
        return (notifier, scheduler)
    }

    var firstMessage: DeliveredNotification {
        DeliveredNotification(id: "m1", content: .message(), date: date.now)
    }

    @Test func aCategorysHandlerGetsItsEventsAndTheRestGoToTheLoop() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        var other = NotificationContent.message()
        other.categoryIdentifier = "reminder"
        try await notifier.schedule(other, id: "r1")
        let handled = Locked<[NotificationEvent]>([])
        notifier.setHandlers([
            NotificationHandler(category: "message") { event in
                handled.set(handled.current + [event])
            }
        ])
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        await scheduler.chooseAction("reply", on: "m1", text: "On my way")
        await scheduler.open("r1")

        #expect(handled.current == [.action("reply", firstMessage, text: "On my way")])
        #expect(recorder.events.map(\.notification?.id) == ["r1"])
    }

    @Test func theSystemHearsAnEventWasHandledWhenItsHandlerReturns() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        let (started, start) = AsyncStream<Void>.makeStream()
        let (finish, finishing) = AsyncStream<Void>.makeStream()
        notifier.setHandlers([
            NotificationHandler(category: "message") { _ in
                start.yield()
                for await _ in finish { break }
            }
        ])
        let responded = Flag()
        let response = Task {
            await scheduler.open("m1")
            responded.set()
        }

        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        await clock.waitForSleepers(count: 1)
        #expect(!responded.isSet)
        finishing.yield()

        await response.value
        #expect(responded.isSet)
    }

    @Test func aHandlerThatTakesTooLongIsCutShortByTheTimeLimit() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        notifier.setHandlers([
            NotificationHandler(category: "message") { _ in
                for await _ in never {}
                _ = keepWaiting
            }
        ])

        let response = Task { await scheduler.open("m1") }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(25))

        #expect(await response.value)
        withExtendedLifetime(notifier) {}
    }

    @Test func aPushIsMarkedRemote() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }
        scheduler.receivePush(NotificationContent(title: "New message"), id: "push-1")

        await scheduler.open("push-1")

        #expect(recorder.events.first?.notification?.isRemote == true)
    }
}
