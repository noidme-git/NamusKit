import Foundation
import Testing
import UserNotifications
@testable import NamusKitNotifications

// Who a notification is about, as the system keeps it.

extension UserNotificationsMappingTests {
    /// The person a notification names reaches the system in its user info, so the foreground and a notification
    /// service extension read it back, and a push's payload can name its person beside `aps`.
    @Test func aNotificationsPersonGoesToTheSystemAndReadsBack() {
        let content = NotificationContent(title: "Sam", person: .ada, userInfo: ["chat": "7"])

        let made = UNMutableNotificationContent.make(content)

        #expect(made.userInfo["notifications.person"] as? String == "person-ada")
        let read = NotificationContent(made)
        #expect(read.person == .ada)
        #expect(read.userInfo == ["chat": "7"])
        #expect(read == content)
        #expect(UNMutableNotificationContent.make(NotificationContent(title: "Sam")).userInfo.isEmpty)
    }

    @Test func aPushNamesItsPersonInItsPayloadAndAnythingElseNamesNobody() {
        let pushed = UNMutableNotificationContent()
        pushed.userInfo = ["aps": ["mutable-content": 1], "notifications.person": "person-ada", "sealed": "abc"]

        let read = NotificationContent(pushed)

        #expect(read.person == .ada)
        #expect(read.userInfo == ["sealed": "abc"])
        for notAPerson: Any in ["", 42, ["person-ada"]] {
            pushed.userInfo = ["notifications.person": notAPerson]
            #expect(NotificationContent(pushed).person == nil)
            #expect(NotificationContent(pushed).userInfo.isEmpty)
        }
    }
}
