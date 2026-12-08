import Foundation
import Testing
@testable import NamusKitNotifications

@Suite("Values")
struct ValueTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Triggers

    @Test func onlyTriggersThatCanFireAreValid() {
        #expect(throws: Never.self) { try NotificationTrigger.immediately.validate() }
        #expect(throws: Never.self) { try NotificationTrigger.after(.seconds(1)).validate() }
        #expect(throws: Never.self) { try NotificationTrigger.after(.seconds(60), repeats: true).validate() }
        #expect(throws: Never.self) { try NotificationTrigger.date(.distantPast).validate() }
        #expect(throws: Never.self) {
            try NotificationTrigger.calendar(matching: DateComponents(weekday: 1)).validate()
        }
        #expect(throws: NotificationError.invalidTrigger) {
            try NotificationTrigger.after(.milliseconds(59_999), repeats: true).validate()
        }
        #expect(throws: NotificationError.invalidTrigger) {
            try NotificationTrigger.calendar(matching: DateComponents(timeZone: .gmt)).validate()
        }
    }

    @Test func aTriggerIsDueAtOnceOnlyWhenItCantWait() {
        #expect(NotificationTrigger.immediately.isDue(at: now))
        #expect(NotificationTrigger.after(.zero).isDue(at: now))
        #expect(!NotificationTrigger.after(.zero, repeats: true).isDue(at: now))
        #expect(!NotificationTrigger.after(.nanoseconds(1)).isDue(at: now))
        #expect(NotificationTrigger.date(now).isDue(at: now))
        #expect(!NotificationTrigger.date(now.addingTimeInterval(0.001)).isDue(at: now))
        #expect(!NotificationTrigger.calendar(matching: DateComponents(hour: 9)).isDue(at: now))
    }

    @Test func durationsBecomeSecondsExactly() {
        #expect(Duration.seconds(90).timeInterval == 90)
        #expect(Duration.milliseconds(1_500).timeInterval == 1.5)
        #expect(Duration.seconds(-2).timeInterval == -2)
    }

    // MARK: Content

    @Test func contentNeedsSomeTextToShow() {
        #expect(throws: NotificationError.emptyContent) { try NotificationContent().validate() }
        #expect(throws: Never.self) { try NotificationContent(title: "Hi").validate() }
        #expect(throws: Never.self) { try NotificationContent(subtitle: "Hi").validate() }
        #expect(throws: Never.self) { try NotificationContent(body: "Hi").validate() }
    }

    @Test func contentPlaysTheDefaultSoundUnlessToldOtherwise() {
        #expect(NotificationContent(title: "Hi").sound == .default)
        #expect(NotificationContent(title: "Hi").interruptionLevel == .active)
        #expect(NotificationContent(title: "Hi").badge == nil)
    }

    // MARK: Events

    @Test func aTextActionIsTrimmedAndAnEmptyOneIsNothing() {
        let notification = DeliveredNotification(id: "m1", content: .message(), date: now)

        #expect(NotificationEvent.action("reply", notification, text: "\n Hi \t").normalized()
            == .action("reply", notification, text: "Hi"))
        #expect(NotificationEvent.action("reply", notification, text: " \n").normalized() == nil)
        #expect(NotificationEvent.action("mark-read", notification).normalized() == .action("mark-read", notification))
        #expect(NotificationEvent.opened(notification).normalized() == .opened(notification))
    }

    @Test func everyEventButSettingsFromTheSettingsAppHasItsNotification() {
        let notification = DeliveredNotification(id: "m1", content: .message(), date: now)

        #expect(NotificationEvent.opened(notification).notification == notification)
        #expect(NotificationEvent.action("reply", notification, text: "Hi").notification == notification)
        #expect(NotificationEvent.dismissed(notification).notification == notification)
        #expect(NotificationEvent.settingsRequested(notification).notification == notification)
        #expect(NotificationEvent.settingsRequested(nil).notification == nil)
    }

    @Test func anEventsKindForLogsCarriesNoText() {
        let notification = DeliveredNotification(id: "m1", content: .message("Secret"), date: now)

        let kinds = [
            NotificationEvent.opened(notification),
            .action("reply", notification, text: "Secret reply"),
            .action("mark-read", notification),
            .dismissed(notification),
            .settingsRequested(nil)
        ].map(\.kind)

        #expect(kinds == ["opened", "text action", "action", "dismissed", "settings requested"])
    }

    // MARK: Categories

    @Test func identifiableValuesCountOncePerIdentifierTheLastWinningInPlace() {
        let actions = [
            NotificationAction(id: "a", title: "First A"),
            NotificationAction(id: "b", title: "B"),
            NotificationAction(id: "a", title: "Last A"),
            NotificationAction(id: "c", title: "C")
        ]

        let unique = actions.uniquedByID()

        #expect(unique.map(\.id) == ["a", "b", "c"])
        #expect(unique.map(\.title) == ["Last A", "B", "C"])
        #expect([NotificationAction]().uniquedByID().isEmpty)
    }

    // MARK: Foreground

    @Test func theStandardPolicyShowsEverything() async {
        let notification = DeliveredNotification(id: "m1", content: .message(), date: now)

        #expect(await PresentationPolicy.standard.presentation(for: notification) == .standard)
    }
}
