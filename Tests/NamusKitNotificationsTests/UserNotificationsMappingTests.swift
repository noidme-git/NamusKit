import Foundation
import Testing
import UserNotifications
@testable import NamusKitNotifications

/// The kit's values as the system's objects and back. None of these needs the system's notification center, which
/// only an app may use.
@Suite("Mapping to the system's objects")
struct UserNotificationsMappingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Actions and categories

    @Test func anActionNeedsTheDeviceUnlockedByDefault() {
        let action = UNNotificationAction.make(NotificationAction(id: "mark-read", title: "Mark as Read"))

        #expect(action.identifier == "mark-read")
        #expect(action.title == "Mark as Read")
        #expect(action.options == [.authenticationRequired])
        #expect(!(action is UNTextInputNotificationAction))
        #expect(action.icon == nil)
    }

    @Test func anActionsOptionsMapOneToOne() {
        let open = UNNotificationAction.make(
            NotificationAction(id: "show", title: "Show", opensApp: true, requiresUnlock: false)
        )
        let delete = UNNotificationAction.make(
            NotificationAction(id: "delete", title: "Delete", systemImage: "trash", isDestructive: true)
        )

        #expect(open.options == [.foreground])
        #expect(delete.options == [.destructive, .authenticationRequired])
        #expect(delete.icon != nil)
    }

    @Test func aTextFieldMakesATextInputAction() throws {
        let made = UNNotificationAction.make(
            NotificationAction(
                id: "reply",
                title: "Reply",
                textInput: .init(buttonTitle: "Send", placeholder: "Message")
            )
        )

        let reply = try #require(made as? UNTextInputNotificationAction)
        #expect(reply.textInputButtonTitle == "Send")
        #expect(reply.textInputPlaceholder == "Message")
        #expect(reply.options == [.authenticationRequired])
    }

    @Test func aCategoryKeepsItsActionsInOrderOncePerIdentifier() {
        let category = NotificationCategory(
            id: "message",
            actions: [
                NotificationAction(id: "reply", title: "Reply"),
                NotificationAction(id: "mark-read", title: "Mark as Read"),
                NotificationAction(id: "reply", title: "Answer")
            ],
            reportsDismissal: true,
            hiddenPreviewsBodyPlaceholder: "New message"
        )

        let made = UNNotificationCategory.make(category)

        #expect(made.identifier == "message")
        #expect(made.actions.map(\.identifier) == ["reply", "mark-read"])
        #expect(made.actions.first?.title == "Answer")
        #expect(made.options == [.customDismissAction])
        #expect(made.hiddenPreviewsBodyPlaceholder == "New message")
    }

    @Test func aCategoryThatDoesntReportDismissalHasNoOptions() {
        #expect(UNNotificationCategory.make(NotificationCategory(id: "plain")).options == [])
    }

    // MARK: Content

    @Test func contentBecomesTheSystemsAndReadsBackTheSame() {
        let content = NotificationContent(
            title: "Asha",
            subtitle: "Family",
            body: "Lunch?",
            sound: .default,
            badge: 3,
            threadIdentifier: "chat-7",
            categoryIdentifier: "message",
            userInfo: ["chat": "7"],
            interruptionLevel: .timeSensitive,
            relevanceScore: 0.75
        )

        let made = UNMutableNotificationContent.make(content)

        #expect(made.title == "Asha")
        #expect(made.subtitle == "Family")
        #expect(made.body == "Lunch?")
        #expect(made.sound != nil)
        #expect(made.badge == 3)
        #expect(made.threadIdentifier == "chat-7")
        #expect(made.categoryIdentifier == "message")
        #expect(made.userInfo["chat"] as? String == "7")
        #expect(made.interruptionLevel == .timeSensitive)
        #expect(made.relevanceScore == 0.75)
        #expect(NotificationContent(made) == content)
    }

    @Test func noThreadNoCategoryAndNoSoundAreEmptyForTheSystem() {
        let made = UNMutableNotificationContent.make(NotificationContent(title: "Hi", sound: nil))

        #expect(made.threadIdentifier.isEmpty)
        #expect(made.categoryIdentifier.isEmpty)
        #expect(made.sound == nil)
        #expect(made.badge == nil)

        let read = NotificationContent(made)
        #expect(read.threadIdentifier == nil)
        #expect(read.categoryIdentifier == nil)
        #expect(read.sound == nil)
    }

    @Test(arguments: [(-1.0, 0.0), (0.4, 0.4), (7.0, 1.0), (Double.nan, 0.0), (-Double.infinity, 0.0)])
    func aRelevanceScoreIsKeptBetweenZeroAndOne(score: Double, kept: Double) {
        let made = UNMutableNotificationContent.make(NotificationContent(title: "Hi", relevanceScore: score))

        #expect(made.relevanceScore == kept)
    }

    @Test func aNegativeBadgeRemovesIt() {
        #expect(UNMutableNotificationContent.make(NotificationContent(title: "Hi", badge: -4)).badge == 0)
    }

    @Test(arguments: NotificationContent.InterruptionLevel.allCases)
    func interruptionLevelsMapBothWays(level: NotificationContent.InterruptionLevel) {
        #expect(NotificationContent.InterruptionLevel(UNNotificationInterruptionLevel(level)) == level)
    }

    @Test func userInfoKeepsTopLevelTextNumbersAndBooleansAsText() {
        let userInfo: [AnyHashable: Any] = [
            "chat": "7",
            "count": 42,
            "ratio": 0.5,
            "urgent": true,
            "muted": false,
            "aps": ["alert": ["title": "Hi"], "mutable-content": 1],
            "list": [1, 2, 3],
            7: "a key that isn't text"
        ]

        let values = NotificationContent.textValues(of: userInfo)

        #expect(values == ["chat": "7", "count": "42", "ratio": "0.5", "urgent": "true", "muted": "false"])
    }

    @Test func changingUserInfoKeepsWhatTheKitCantRead() {
        let current: [AnyHashable: Any] = ["aps": ["badge": 1], "chat": "7", "sealed": "abc", "kind": "message"]

        let changed = NotificationContent.userInfo(
            current,
            changedFrom: ["chat": "7", "sealed": "abc", "kind": "message"],
            to: ["chat": "7", "kind": "reply", "sender": "asha"]
        )

        #expect(changed["aps"] != nil)
        #expect(changed["chat"] as? String == "7")
        #expect(changed["sealed"] == nil)
        #expect(changed["kind"] as? String == "reply")
        #expect(changed["sender"] as? String == "asha")
    }

    @Test func applyingChangesSetsOnlyWhatChanged() {
        let pushed = UNMutableNotificationContent()
        pushed.title = "New message"
        pushed.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "chime.caf"))
        pushed.userInfo = ["aps": ["mutable-content": 1], "sealed": "abc"]
        let read = NotificationContent(pushed)
        let sound = pushed.sound
        var changed = read
        changed.title = "Asha"
        changed.body = "Lunch?"

        pushed.apply(changed, changedFrom: read)

        #expect(pushed.title == "Asha")
        #expect(pushed.body == "Lunch?")
        #expect(pushed.sound === sound)
        #expect(pushed.userInfo["aps"] != nil)
        #expect(pushed.userInfo["sealed"] as? String == "abc")
    }

    // MARK: Triggers

    @Test func aTriggerDueAtOnceHasNoSystemTrigger() throws {
        #expect(try NotificationTrigger.immediately.systemTrigger(now: now) == nil)
        #expect(try NotificationTrigger.after(.zero).systemTrigger(now: now) == nil)
        #expect(try NotificationTrigger.date(now).systemTrigger(now: now) == nil)
        #expect(try NotificationTrigger.date(now.addingTimeInterval(-60)).systemTrigger(now: now) == nil)
    }

    @Test func aDelayBecomesATimeInterval() throws {
        let made = try NotificationTrigger.after(.milliseconds(90_500)).systemTrigger(now: now)

        let trigger = try #require(made as? UNTimeIntervalNotificationTrigger)
        #expect(trigger.timeInterval == 90.5)
        #expect(!trigger.repeats)
    }

    @Test func aRepeatingDelayRepeats() throws {
        let made = try NotificationTrigger.after(.seconds(3_600), repeats: true).systemTrigger(now: now)

        let trigger = try #require(made as? UNTimeIntervalNotificationTrigger)
        #expect(trigger.timeInterval == 3_600)
        #expect(trigger.repeats)
    }

    @Test func aDateBecomesTheTimeUntilIt() throws {
        let made = try NotificationTrigger.date(now.addingTimeInterval(7_200)).systemTrigger(now: now)

        let trigger = try #require(made as? UNTimeIntervalNotificationTrigger)
        #expect(trigger.timeInterval == 7_200)
        #expect(!trigger.repeats)
    }

    @Test func calendarComponentsBecomeACalendarTrigger() throws {
        let components = DateComponents(hour: 9, minute: 30)

        let made = try NotificationTrigger.calendar(matching: components, repeats: true).systemTrigger(now: now)

        let trigger = try #require(made as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents == components)
        #expect(trigger.repeats)
    }

    @Test func aTriggerThatCanNeverFireMakesNoSystemTrigger() {
        #expect(throws: NotificationError.invalidTrigger) {
            try NotificationTrigger.after(.seconds(30), repeats: true).systemTrigger(now: now)
        }
        #expect(throws: NotificationError.invalidTrigger) {
            try NotificationTrigger.calendar(matching: DateComponents()).systemTrigger(now: now)
        }
    }

    @Test func systemTriggersReadBack() {
        let interval = UNTimeIntervalNotificationTrigger(timeInterval: 120, repeats: false)
        let calendar = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 8, weekday: 2), repeats: true)

        #expect(NotificationTrigger(nil) == .immediately)
        #expect(NotificationTrigger(interval) == .after(.seconds(120)))
        let mondaysAtEight = DateComponents(hour: 8, weekday: 2)
        #expect(NotificationTrigger(calendar) == .calendar(matching: mondaysAtEight, repeats: true))
    }

    @Test func aRequestReadsBack() {
        let content = UNMutableNotificationContent.make(.message())
        let request = UNNotificationRequest(
            identifier: "m1",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: true)
        )

        #expect(NotificationRequest(request) == NotificationRequest(
            id: "m1",
            content: .message(),
            trigger: .after(.seconds(60), repeats: true)
        ))
    }

    // MARK: Permission, presentation, responses and errors

    @Test func authorizationOptionsMapOneToOne() {
        let special: NotificationAuthorization.Options = [.provisional, .criticalAlert, .providesAppSettings]

        #expect(UNAuthorizationOptions(NotificationAuthorization.Options.standard) == [.alert, .sound, .badge])
        #expect(UNAuthorizationOptions(special) == [.provisional, .criticalAlert, .providesAppNotificationSettings])
        #expect(UNAuthorizationOptions(NotificationAuthorization.Options()).isEmpty)
    }

    @Test func authorizationStatusesMap() {
        #expect(NotificationAuthorization(UNAuthorizationStatus.notDetermined) == .notDetermined)
        #expect(NotificationAuthorization(UNAuthorizationStatus.denied) == .denied)
        #expect(NotificationAuthorization(UNAuthorizationStatus.authorized) == .authorized)
        #expect(NotificationAuthorization(UNAuthorizationStatus.provisional) == .provisional)
    }

    @Test func presentationMapsOneToOne() {
        #expect(UNNotificationPresentationOptions(ForegroundPresentation.standard) == [.banner, .list, .sound, .badge])
        #expect(UNNotificationPresentationOptions(ForegroundPresentation.list) == [.list])
        #expect(UNNotificationPresentationOptions(ForegroundPresentation()).isEmpty)
    }

    @Test func responsesBecomeEvents() {
        let notification = DeliveredNotification(id: "m1", content: .message(), date: now)

        let tap = UNNotificationDefaultActionIdentifier
        let dismissal = UNNotificationDismissActionIdentifier

        #expect(NotificationEvent(actionIdentifier: tap, text: nil, notification: notification)
            == .opened(notification))
        #expect(NotificationEvent(actionIdentifier: dismissal, text: nil, notification: notification)
            == .dismissed(notification))
        #expect(NotificationEvent(actionIdentifier: "reply", text: "Hi", notification: notification)
            == .action("reply", notification, text: "Hi"))
    }

    @Test func systemErrorsMapToTheKitsOwn() {
        #expect(NotificationError(systemError: NSError(domain: UNErrorDomain, code: 1)) == .notAllowed)
        #expect(NotificationError(systemError: NSError(domain: UNErrorDomain, code: 1400)) == .invalidTrigger)
        #expect(NotificationError(systemError: NSError(domain: UNErrorDomain, code: 1401)) == .emptyContent)
        #expect(NotificationError(systemError: NSError(domain: UNErrorDomain, code: 1600))
            == .unexpected(domain: UNErrorDomain, code: 1600))
        #expect(NotificationError(systemError: NSError(domain: NSCocoaErrorDomain, code: 4))
            == .unexpected(domain: NSCocoaErrorDomain, code: 4))
    }
}
