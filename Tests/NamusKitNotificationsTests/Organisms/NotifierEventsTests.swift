import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

@Suite("What the person does, as events", .timeLimit(.minutes(1)))
struct NotifierEventsTests {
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

    @Test func aTapOpensTheAppWithItsNotification() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        #expect(await scheduler.open("m1"))

        #expect(recorder.events == [.opened(firstMessage)])
        #expect(scheduler.delivered.isEmpty)
    }

    @Test func aButtonActionCarriesItsIdentifierAndNoText() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        await scheduler.chooseAction("mark-read", on: "m1")

        #expect(recorder.events == [.action("mark-read", firstMessage)])
    }

    @Test(arguments: ["On my way", "  On my way \n", "", " \n\t ", "    indented()"])
    func aReplyCarriesExactlyWhatWasTyped(text: String) async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        await scheduler.chooseAction("reply", on: "m1", text: text)

        #expect(recorder.events == [.action("reply", firstMessage, text: text)])
    }

    @Test func aDismissalIsAnEvent() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        await scheduler.dismiss("m1")

        #expect(recorder.events == [.dismissed(firstMessage)])
    }

    @Test func askingForTheAppsSettingsIsAnEventWithOrWithoutANotification() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        await scheduler.openSettings(from: "m1")
        await scheduler.openSettings()

        #expect(recorder.events == [.settingsRequested(firstMessage), .settingsRequested(nil)])
    }

    @Test func respondingToANotificationThatIsntShowingDoesNothing() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        #expect(await !scheduler.open("unknown"))
        #expect(recorder.events.isEmpty)
    }

    @Test func eventsBeforeTheLoopStartsWaitForItInOrder() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        try await notifier.schedule(.message(), id: "m2")
        // Nobody is looping yet, as when a tap launched the app: both responses wait, each with its time limit running.
        let first = Task { await scheduler.open("m1") }
        await clock.waitForSleepers(count: 1)
        let second = Task { await scheduler.chooseAction("mark-read", on: "m2") }
        await clock.waitForSleepers(count: 2)

        var events = notifier.events.makeAsyncIterator()
        let opened = await events.next()
        let action = await events.next()
        let last = Task { [events] in
            var events = events
            _ = await events.next()
        }

        #expect(opened == .opened(firstMessage))
        #expect(action?.notification?.id == "m2")
        #expect(await first.value)
        #expect(await second.value)
        last.cancel()
        withExtendedLifetime(notifier) {}
    }

    @Test func theSystemHearsAnEventWasHandledOnlyWhenTheLoopAsksForTheNext() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        let responded = Flag()
        let response = Task {
            await scheduler.open("m1")
            responded.set()
        }

        var events = notifier.events.makeAsyncIterator()
        let event = await events.next()
        #expect(event == .opened(firstMessage))
        // The time limit is running, so the response waits for the app.
        await clock.waitForSleepers(count: 1)
        #expect(!responded.isSet)

        let next = Task { [events] in
            var events = events
            return await events.next()
        }
        await response.value
        #expect(responded.isSet)
        next.cancel()
        withExtendedLifetime(notifier) {}
    }

    @Test func endingTheLoopTellsTheSystemTheLastEventWasHandled() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        let response = Task { await scheduler.open("m1") }

        let loop = Task {
            for await _ in notifier.events {
                break
            }
        }
        await loop.value

        #expect(await response.value)
    }

    @Test func whenTheTimeLimitRunsOutTheSystemIsToldAndTheEventStillComes() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)

        let response = Task { await scheduler.open("m1") }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(25))

        #expect(await response.value)
        var events = notifier.events.makeAsyncIterator()
        let event = await events.next()
        #expect(event == .opened(firstMessage))
    }

    @Test func theTimeLimitCanBeShortened() async throws {
        let clock = ManualClock()
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let notifier = Notifier(scheduler: scheduler, responseTimeLimit: .seconds(5), clock: clock)
        try await notifier.schedule(.message(), id: "m1")

        let response = Task { await scheduler.open("m1") }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .seconds(1))

        #expect(await response.value)
        #expect(clock.sleeperCount == 0)
        withExtendedLifetime(notifier) {}
    }

    /// A loop whose task is cancelled, such as a view's task when the view goes away, ends; the events after it wait
    /// for the next loop, and the system isn't told they were handled before then.
    @Test func afterALoopIsCancelledTheNextLoopGetsTheEvents() async throws {
        let clock = ManualClock()
        let (notifier, scheduler) = try await makeNotifier(clock: clock)
        let cancelled = EventRecorder.recording(notifier)
        cancelled.stop()
        await cancelled.ended()

        let response = Task { await scheduler.open("m1") }
        await clock.waitForSleepers(count: 1)
        let recorder = EventRecorder.recording(notifier)
        defer { recorder.stop() }

        #expect(await response.value)
        #expect(recorder.events == [.opened(firstMessage)])
        #expect(cancelled.events.isEmpty)
    }

    @Test func aNewLoopReplacesTheOneBeforeWhichEnds() async throws {
        let (notifier, scheduler) = try await makeNotifier()
        let first = EventRecorder.recording(notifier)
        let second = EventRecorder.recording(notifier)
        defer { second.stop() }

        await first.ended()
        await scheduler.open("m1")

        #expect(first.events.isEmpty)
        #expect(second.events == [.opened(firstMessage)])
    }

    @Test func eventsEndWhenTheNotifierGoes() async throws {
        let scheduler = InMemoryNotificationScheduler()
        var notifier: Notifier? = Notifier(scheduler: scheduler)
        let events = try #require(notifier?.events)

        notifier = nil

        var iterator = events.makeAsyncIterator()
        let event = await iterator.next()
        #expect(event == nil)
    }

    // MARK: In the foreground

    @Test func theStandardPolicyShowsEverything() async throws {
        let (notifier, scheduler) = try await makeNotifier()

        #expect(await scheduler.present(firstMessage) == .standard)
        #expect(ForegroundPresentation.standard == [.banner, .list, .sound, .badge])
        withExtendedLifetime(notifier) {}
    }

    @Test func onceTheNotifierIsGoneTheSchedulerShowsNothingInTheForeground() async throws {
        let scheduler = InMemoryNotificationScheduler()
        var notifier: Notifier? = Notifier(scheduler: scheduler)
        #expect(await scheduler.present(firstMessage) == .standard)

        notifier = nil

        #expect(notifier == nil)
        #expect(await scheduler.present(firstMessage) == [])
    }

    @Test func aPolicyCanShowNothingForTheConversationOnScreen() async throws {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let onScreen = PresentationPolicy { notification in
            notification.content.threadIdentifier == "chat-7" ? [] : [.banner, .sound]
        }
        let notifier = Notifier(scheduler: scheduler, presentation: onScreen)
        let elsewhere = DeliveredNotification(id: "m2", content: .message(thread: "chat-9"), date: date.now)

        #expect(await scheduler.present(firstMessage) == [])
        #expect(await scheduler.present(elsewhere) == [.banner, .sound])
        withExtendedLifetime(notifier) {}
    }

    @Test func thePolicyCanBeReplacedLater() async throws {
        let (notifier, scheduler) = try await makeNotifier()

        notifier.setPresentationPolicy(PresentationPolicy { _ in [.list] })

        #expect(await scheduler.present(firstMessage) == [.list])
        withExtendedLifetime(notifier) {}
    }

    @Test func aMutedThreadShowsNothingWhateverThePolicy() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let asked = Flag()
        let policy = PresentationPolicy { _ in
            asked.set()
            return .standard
        }
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, presentation: policy)
        try mutes.mute("chat-7")
        let push = DeliveredNotification(id: "p1", content: .message(), date: date.now, isRemote: true)

        #expect(await scheduler.present(push) == [])
        #expect(!asked.isSet)

        try mutes.unmute("chat-7")
        #expect(await scheduler.present(push) == .standard)
        #expect(asked.isSet)
        withExtendedLifetime(notifier) {}
    }

    @Test func aCriticalNotificationInAMutedThreadShowsAsUsual() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        try mutes.mute("chat-7")
        let (notifier, scheduler) = try await makeNotifier(mutes: mutes)
        var content = NotificationContent.message()
        content.interruptionLevel = .critical
        let alert = DeliveredNotification(id: "sos", content: content, date: date.now, isRemote: true)

        #expect(await scheduler.present(alert) == .standard)
        withExtendedLifetime(notifier) {}
    }

    @Test func aQuietMuteShowsInTheListWithoutABannerOrSound() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), policy: MutePolicy { _ in .quiet }, now: date.clock)
        try mutes.mute("chat-7")
        let (notifier, scheduler) = try await makeNotifier(mutes: mutes)
        let push = DeliveredNotification(id: "p1", content: .message(), date: date.now, isRemote: true)

        #expect(await scheduler.present(push) == [.list, .badge])
        withExtendedLifetime(notifier) {}
    }
}
