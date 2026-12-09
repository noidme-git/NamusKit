import Foundation
import NamusKitNotifications
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// Reminders go through the app's notifier under a prefix of their own, so the kit sees, replaces and removes only its
/// own.
struct ReminderScheduleTests {
    let clock: ManualClock
    let scheduler: InMemoryNotificationScheduler
    let notifier: Notifier
    let reminders: ReminderSchedule

    init() {
        let clock = ManualClock()
        self.clock = clock
        scheduler = InMemoryNotificationScheduler(now: { clock.date })
        notifier = Notifier(scheduler: scheduler, clock: clock, now: { clock.date })
        reminders = ReminderSchedule(notifier: notifier)
    }

    let later = NotificationTrigger.date(Date(timeIntervalSince1970: 1_767_225_600 + 3600))

    @Test func aReminderIsScheduledUnderTheKitsPrefixAndReadBackWithoutIt() async throws {
        let content = NotificationContent(title: "Charge your phone")
        let outcome = try await reminders.schedule(content, id: "charge", trigger: later)
        #expect(outcome == .scheduled)
        #expect(scheduler.pending.map(\.id) == ["safety.charge"])

        let read = await reminders.reminders()
        #expect(read.map(\.id) == ["charge"])
        #expect(read.first?.content.title == "Charge your phone")
        #expect(read.first?.trigger == later)
    }

    @Test func schedulingTheSameIdentifierAgainReplacesIt() async throws {
        try await reminders.schedule(NotificationContent(title: "One"), id: "route", trigger: later)
        try await reminders.schedule(NotificationContent(title: "Two"), id: "route", trigger: later)
        #expect(await reminders.reminders().map(\.content.title) == ["Two"])
    }

    @Test func removingTakesDownOnlyTheKitsReminders() async throws {
        try await notifier.schedule(NotificationContent(title: "Lunch?"), id: "chat-7", trigger: later)
        try await notifier.schedule(NotificationContent(title: "Delivered"), id: "delivered-chat")
        try await reminders.schedule(NotificationContent(title: "Leaving soon?"), id: "route", trigger: later)
        try await reminders.schedule(NotificationContent(title: "Check in"), id: "check-in.due", trigger: later)
        try await reminders.schedule(NotificationContent(title: "Shown"), id: "shown")

        await reminders.remove(["route"])
        #expect(scheduler.pending.map(\.id).sorted() == ["chat-7", "safety.check-in.due"])

        await reminders.removeAll()
        #expect(scheduler.pending.map(\.id) == ["chat-7"])
        #expect(scheduler.delivered.map(\.id) == ["delivered-chat"])
        #expect(await reminders.reminders().isEmpty)
        await reminders.remove([])
    }

    @Test func aReminderTheNotifierRefusesThrows() async {
        await #expect(throws: NotificationError.emptyContent) {
            try await reminders.schedule(NotificationContent(), id: "empty")
        }
        scheduler.failure = .notAllowed
        await #expect(throws: NotificationError.notAllowed) {
            try await reminders.schedule(NotificationContent(title: "Check in"), id: "check-in.due", trigger: later)
        }
    }

    @Test func aPrefixOfTheAppsOwnKeepsItsRemindersApart() async throws {
        let mine = ReminderSchedule(notifier: notifier, prefix: "walk.")
        try await mine.schedule(NotificationContent(title: "Home yet?"), id: "home", trigger: later)
        try await reminders.schedule(NotificationContent(title: "Check in"), id: "check-in.due", trigger: later)
        #expect(await mine.reminders().map(\.id) == ["home"])
        await mine.removeAll()
        #expect(scheduler.pending.map(\.id) == ["safety.check-in.due"])
    }
}
