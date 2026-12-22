import Foundation
import Testing
import UserNotifications
@testable import NamusKitNotifications

@Suite("User info as JSON, to the system and back")
struct UserInfoMappingTests {
    @Test func userInfoReadsAsJSONWithoutThePushsOwnDictionary() {
        let userInfo: [AnyHashable: Any] = [
            "chat": "7",
            "count": 42,
            "ratio": 0.5,
            "urgent": true,
            "muted": false,
            "aps": ["alert": ["title": "Hi"], "mutable-content": 1],
            "list": [1, "two", NSNull()],
            "sender": ["name": "Sam", "id": 9],
            "sent": Date(),
            "blob": Data([1, 2]),
            7: "a key that isn't text"
        ]

        let values = NotificationContent.values(of: userInfo)

        #expect(values == [
            "chat": "7",
            "count": 42,
            "ratio": 0.5,
            "urgent": true,
            "muted": false,
            "list": [1, "two", nil],
            "sender": ["name": "Sam", "id": 9]
        ])
    }

    @Test func nullsAreLeftOutOfWhatTheSystemKeeps() {
        let made = UNMutableNotificationContent.make(NotificationContent(
            title: "Hi",
            userInfo: ["gone": nil, "list": [1, nil], "object": ["kept": "yes", "gone": nil]]
        ))

        #expect(made.userInfo["gone"] == nil)
        #expect(made.userInfo["list"] as? [Double] == [1])
        #expect(made.userInfo["object"] as? [String: String] == ["kept": "yes"])
    }

    @Test func changingUserInfoKeepsThePushsOwnDictionary() {
        let current: [AnyHashable: Any] = ["aps": ["badge": 1], "chat": "7", "sealed": "abc", "kind": "message"]

        let changed = NotificationContent.userInfo(
            current,
            changedFrom: ["chat": "7", "sealed": "abc", "kind": "message"],
            to: ["chat": "7", "kind": "reply", "sender": ["name": "Sam"]]
        )

        #expect(changed["aps"] != nil)
        #expect(changed["chat"] as? String == "7")
        #expect(changed["sealed"] == nil)
        #expect(changed["kind"] as? String == "reply")
        #expect(changed["sender"] as? [String: String] == ["name": "Sam"])
    }

    @Test func contentReadsBackAsTheSystemKeepsIt() {
        let content = NotificationContent(
            title: "Hi",
            sound: .critical(volume: 0.4),
            badge: -2,
            threadIdentifier: "",
            categoryIdentifier: "",
            userInfo: ["aps": ["badge": 1], "kept": [1, nil]],
            relevanceScore: 3
        )

        let expected = NotificationContent(
            title: "Hi",
            sound: .default,
            badge: 0,
            userInfo: ["kept": [1]],
            relevanceScore: 1
        )
        #expect(content.readBack == expected)
        #expect(NotificationContent(UNMutableNotificationContent.make(content)) == expected)
    }

    /// The person is kept under its own key in what the system keeps: set in the user info by hand, the key gives
    /// way to the person, and the user info reads back without it.
    @Test func thePersonsKeyIsTheContentsOwn() {
        let content = NotificationContent(
            title: "Hi",
            person: .sam,
            userInfo: ["notifications.person": "person-ada", "kept": "yes"]
        )

        let expected = NotificationContent(title: "Hi", person: .sam, userInfo: ["kept": "yes"])
        #expect(content.readBack == expected)
        #expect(NotificationContent(UNMutableNotificationContent.make(content)) == expected)
    }
}
