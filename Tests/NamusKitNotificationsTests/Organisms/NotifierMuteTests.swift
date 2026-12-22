import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Mutes, as a notifier follows them")
struct NotifierMuteTests {
    let date = TestDate()

    /// A notifier on the test's clock, with a mute list in which chat-7 is muted for an hour.
    func makeMutedNotifier(policy: MutePolicy = .standard) throws -> (Notifier, InMemoryNotificationScheduler) {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let mutes = MuteList(store: InMemoryFileStore(), policy: policy, now: date.clock)
        try mutes.mute("chat-7", for: MuteLength(.seconds(3_600)))
        return (Notifier(scheduler: scheduler, mutes: mutes, now: date.clock), scheduler)
    }

    @Test func aMutedThreadSchedulesNothingUntilTheMuteEnds() async throws {
        let (notifier, scheduler) = try makeMutedNotifier()

        #expect(try await notifier.schedule(.message("Muted"), id: "m1") == .heldBack)
        #expect(try await notifier.schedule(.message("Other chat", thread: "chat-9"), id: "m2") == .scheduled)
        try await notifier.schedule(.message("No thread", thread: nil), id: "m3")
        date.advance(by: 3_600)
        #expect(try await notifier.schedule(.message("After the mute"), id: "m4") == .scheduled)

        #expect(scheduler.delivered.map(\.id) == ["m2", "m3", "m4"])
    }

    @Test func aMuteHoldsBackOnlyWhatWouldArriveWhileItLasts() async throws {
        let (notifier, scheduler) = try makeMutedNotifier()
        let daily = NotificationTrigger.calendar(matching: DateComponents(hour: 9, minute: 30), repeats: true)
        struct Case {
            let id: String
            let trigger: NotificationTrigger
            let outcome: SchedulingOutcome
        }
        let cases = [
            Case(id: "in-half-an-hour", trigger: .after(.seconds(1_800)), outcome: .heldBack),
            Case(id: "at-half-past", trigger: .date(date.now + 1_800), outcome: .heldBack),
            Case(id: "tomorrow", trigger: .after(.seconds(24 * 3_600)), outcome: .scheduled),
            Case(id: "in-two-hours", trigger: .date(date.now + 2 * 3_600), outcome: .scheduled),
            Case(id: "as-it-ends", trigger: .date(date.now + 3_600), outcome: .scheduled),
            Case(id: "every-two-hours", trigger: .after(.seconds(2 * 3_600), repeats: true), outcome: .scheduled),
            Case(id: "every-minute", trigger: .after(.seconds(60), repeats: true), outcome: .scheduled),
            Case(id: "daily", trigger: daily, outcome: .scheduled)
        ]

        for scheduled in cases {
            let outcome = try await notifier.schedule(.message(), id: scheduled.id, trigger: scheduled.trigger)
            #expect(outcome == scheduled.outcome, "\(scheduled.id)")
        }

        let kept = cases.filter { $0.outcome == .scheduled }.map(\.id)
        #expect(scheduler.pending.map(\.id) == kept)
    }

    @Test(arguments: [NotificationContent.InterruptionLevel.critical, .timeSensitive])
    func criticalAndTimeSensitiveNotificationsGetThroughAMute(level: NotificationContent.InterruptionLevel)
        async throws {
        let (notifier, scheduler) = try makeMutedNotifier()
        var alert = NotificationContent.message("Help")
        alert.interruptionLevel = level
        alert.sound = .critical()

        #expect(try await notifier.schedule(alert, id: "alert") == .scheduled)

        #expect(scheduler.delivered.map(\.content.interruptionLevel) == [level])
        #expect(scheduler.delivered.map(\.content.sound) == [.default])
    }

    @Test func aPolicyCanHoldBackATimeSensitiveNotificationButNeverACriticalOne() async throws {
        let (notifier, scheduler) = try makeMutedNotifier(policy: MutePolicy { _ in .holdBack })
        var reminder = NotificationContent.message("Due")
        reminder.interruptionLevel = .timeSensitive
        var alert = NotificationContent.message("Help")
        alert.interruptionLevel = .critical

        #expect(try await notifier.schedule(reminder, id: "reminder") == .heldBack)
        #expect(try await notifier.schedule(alert, id: "alert") == .scheduled)

        #expect(scheduler.delivered.map(\.id) == ["alert"])
    }

    // MARK: People

    @Test func aMutedPersonsNotificationsAreHeldBackInEveryThread() async throws {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        try mutes.mute(.ada, for: .eightHours)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, now: date.clock)

        #expect(try await notifier.schedule(.message(thread: "chat-ada", person: .ada), id: "m1") == .heldBack)
        #expect(try await notifier.schedule(.message(thread: "about-ada-bike", person: .ada), id: "m2") == .heldBack)
        #expect(try await notifier.schedule(.message(thread: "chat-sam", person: .sam), id: "m3") == .scheduled)

        #expect(scheduler.delivered.map(\.id) == ["m3"])
    }

    /// A notification whose thread and person are both muted stays muted until the later of the two mutes ends.
    @Test func aNotificationIsHeldBackUntilBothItsThreadsAndItsPersonsMutesEnd() async throws {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        try mutes.mute("chat-7", for: MuteLength(.seconds(3_600)))
        try mutes.mute(.ada, for: MuteLength(.seconds(3 * 3_600)))
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, now: date.clock)
        let fromAda = NotificationContent.message(thread: "chat-7", person: .ada)
        let inTwoHours = NotificationTrigger.after(.seconds(2 * 3_600))

        #expect(try await notifier.schedule(fromAda, id: "ada-in-two-hours", trigger: inTwoHours) == .heldBack)
        #expect(try await notifier.schedule(.message(), id: "thread-in-two-hours", trigger: inTwoHours) == .scheduled)
        let inFourHours = NotificationTrigger.after(.seconds(4 * 3_600))
        #expect(try await notifier.schedule(fromAda, id: "ada-in-four-hours", trigger: inFourHours) == .scheduled)

        #expect(scheduler.pending.map(\.id) == ["thread-in-two-hours", "ada-in-four-hours"])
    }

    @Test func aMutedPersonsNotificationInTheForegroundShowsNothing() async throws {
        let scheduler = InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        try mutes.mute(.ada)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, now: date.clock)
        let fromAda = DeliveredNotification(id: "m1", content: .message(person: .ada), date: date.now)
        let fromSam = DeliveredNotification(id: "m2", content: .message(person: .sam), date: date.now)

        #expect(await scheduler.present(fromAda) == [])
        #expect(await scheduler.present(fromSam) == .standard)
        withExtendedLifetime(notifier) {}
    }

    @Test func aQuietMuteSchedulesItPassiveAndSilent() async throws {
        let (notifier, scheduler) = try makeMutedNotifier(policy: MutePolicy { _ in .quiet })

        #expect(try await notifier.schedule(.message(), id: "m1") == .scheduledQuietly)

        let delivered = try #require(scheduler.delivered.first)
        #expect(delivered.content.interruptionLevel == .passive)
        #expect(delivered.content.sound == nil)
        #expect(delivered.content.badge == NotificationContent.message().badge)
    }
}
