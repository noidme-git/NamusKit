import Foundation
import Testing
@testable import NamusKitNotifications

@Suite("The in-memory scheduler as a stand-in for the system", .timeLimit(.minutes(1)))
struct InMemoryNotificationSchedulerTests {
    let date = TestDate()

    func makeScheduler() -> InMemoryNotificationScheduler {
        InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
    }

    @Test func aScheduledNotificationIsDeliveredWhenItsTriggerFires() async throws {
        let scheduler = makeScheduler()
        try await scheduler.add(NotificationRequest(id: "r1", content: .message(), trigger: .after(.seconds(60))))
        date.advance(by: 60)

        #expect(scheduler.deliver("r1"))

        #expect(scheduler.pending.isEmpty)
        #expect(scheduler.delivered == [DeliveredNotification(id: "r1", content: .message(), date: date.now)])
        #expect(!scheduler.deliver("r1"))
    }

    @Test func aRepeatingNotificationStaysScheduledOnceDelivered() async throws {
        let scheduler = makeScheduler()
        let daily = NotificationRequest(
            id: "daily",
            content: .message(),
            trigger: .calendar(matching: DateComponents(hour: 9), repeats: true)
        )
        try await scheduler.add(daily)

        scheduler.deliver("daily")
        scheduler.deliver("daily")

        #expect(scheduler.pending == [daily])
        #expect(scheduler.delivered.map(\.id) == ["daily"])
    }

    @Test func anIntervalReadsBackAsTheDateItDeliversAtAsTheSystemsDoes() async throws {
        let scheduler = makeScheduler()
        let hourly = NotificationTrigger.after(.seconds(3_600), repeats: true)

        try await scheduler.add(NotificationRequest(id: "once", content: .message(), trigger: .after(.seconds(90))))
        try await scheduler.add(NotificationRequest(id: "hourly", content: .message(), trigger: hourly))

        #expect(scheduler.pending.map(\.trigger) == [.date(date.now + 90), hourly])
    }

    @Test func contentReadsBackAsTheSystemsDoes() async throws {
        let scheduler = makeScheduler()
        var content = NotificationContent.message()
        content.sound = .named("chime.caf")
        content.userInfo["gone"] = .null
        content.userInfo["aps"] = ["badge": 1]

        try await scheduler.add(NotificationRequest(id: "m1", content: content))

        #expect(scheduler.delivered.first?.content == content.readBack)
        #expect(scheduler.delivered.first?.content.sound == .default)
        #expect(scheduler.delivered.first?.content.userInfo == ["chat": "7"])
    }

    @Test func aDateThatHasPassedDeliversAtOnceByItsClock() async throws {
        let scheduler = makeScheduler()

        try await scheduler.add(NotificationRequest(id: "late", content: .message(), trigger: .date(date.now)))
        try await scheduler.add(NotificationRequest(id: "soon", content: .message(), trigger: .date(date.now + 1)))

        #expect(scheduler.delivered.map(\.id) == ["late"])
        #expect(scheduler.pending.map(\.id) == ["soon"])
    }

    @Test func itRefusesWhatTheSystemRefuses() async throws {
        let scheduler = makeScheduler()

        await #expect(throws: NotificationError.emptyContent) {
            try await scheduler.add(NotificationRequest(id: "m1", content: NotificationContent()))
        }
        await #expect(throws: NotificationError.invalidTrigger) {
            let everySecond = NotificationTrigger.after(.seconds(1), repeats: true)
            try await scheduler.add(NotificationRequest(id: "m1", content: .message(), trigger: everySecond))
        }
        #expect(scheduler.pending.isEmpty)
        #expect(scheduler.delivered.isEmpty)
    }

    @Test func aFailureIsThrownByEveryCallThatCanFail() async throws {
        let scheduler = makeScheduler()
        scheduler.failure = .unexpected(domain: "Test", code: 7)

        await #expect(throws: NotificationError.unexpected(domain: "Test", code: 7)) {
            try await scheduler.add(NotificationRequest(id: "m1", content: .message()))
        }
        await #expect(throws: NotificationError.unexpected(domain: "Test", code: 7)) {
            try await scheduler.setBadgeCount(1)
        }
        await #expect(throws: NotificationError.unexpected(domain: "Test", code: 7)) {
            try await scheduler.requestAuthorization(.standard)
        }

        scheduler.failure = nil
        try await scheduler.add(NotificationRequest(id: "m1", content: .message()))
        #expect(scheduler.delivered.map(\.id) == ["m1"])
    }

    @Test func aPushIsDeliveredAsRemote() {
        let scheduler = makeScheduler()

        scheduler.receivePush(NotificationContent(title: "New message"), id: "p1")

        #expect(scheduler.delivered == [
            DeliveredNotification(
                id: "p1",
                content: NotificationContent(title: "New message"),
                date: date.now,
                isRemote: true
            )
        ])
    }

    @Test func withoutADelegateNothingIsShownInTheForegroundAndResponsesGoNowhere() async throws {
        let scheduler = makeScheduler()
        try await scheduler.add(NotificationRequest(id: "m1", content: .message()))
        let notification = try #require(scheduler.delivered.first)

        #expect(await scheduler.present(notification) == [])
        #expect(await scheduler.open("m1"))
        #expect(scheduler.delivered.isEmpty)
    }

    @Test func respondingTakesTheNotificationDown() async throws {
        let scheduler = makeScheduler()
        try await scheduler.add(NotificationRequest(id: "m1", content: .message()))
        try await scheduler.add(NotificationRequest(id: "m2", content: .message()))
        try await scheduler.add(NotificationRequest(id: "m3", content: .message()))

        await scheduler.chooseAction("mark-read", on: "m1")
        await scheduler.dismiss("m2")

        #expect(scheduler.delivered.map(\.id) == ["m3"])
        #expect(await !scheduler.dismiss("m2"))
    }

    @Test func aDelegateCanBeTakenAway() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let notification = DeliveredNotification(id: "m1", content: .message(), date: date.now)
        #expect(await scheduler.present(notification) == .standard)

        scheduler.setDelegate(nil)

        #expect(await scheduler.present(notification) == [])
        withExtendedLifetime(notifier) {}
    }
}
