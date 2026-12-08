import Foundation
import NamusKitCore
import Synchronization
import Testing
import UserNotifications
@testable import NamusKitNotifications

@Suite("Changing pushes in a notification service extension")
struct PushContentModifierTests {
    /// A push as a server sends one: words that name no one, its own sound, and a sealed message in its user info.
    func makePush(thread: String = "chat-7") -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "New message"
        content.threadIdentifier = thread
        content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "chime.caf"))
        content.userInfo = ["aps": ["mutable-content": 1], "sealed": "c2VhbGVk", "chat": "7"]
        return UNNotificationRequest(identifier: "push-1", content: content, trigger: nil)
    }

    @Test func theChangeIsShownAndWhatItLeftAloneStaysAsThePushHadIt() async throws {
        let push = makePush()
        let modifier = PushContentModifier { push in
            var content = push.content
            content.title = "Asha"
            content.body = "Lunch?"
            content.userInfo["sealed"] = nil
            content.userInfo["sender"] = "asha"
            return content
        }
        let handed = HandedContent()

        await modifier.begin(push, contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.title == "Asha")
        #expect(shown.body == "Lunch?")
        #expect(shown.threadIdentifier == "chat-7")
        #expect(shown.sound == push.content.sound)
        #expect(shown.sound != UNNotificationSound.default)
        #expect(shown.userInfo["aps"] != nil)
        #expect(shown.userInfo["sealed"] == nil)
        #expect(shown.userInfo["sender"] as? String == "asha")
        #expect(shown.userInfo["chat"] as? String == "7")
    }

    @Test func theChangeSeesThePushAsItCame() async throws {
        let seen = Locked<NotificationRequest?>(nil)
        let modifier = PushContentModifier { push in
            seen.set(push)
            return nil
        }

        await modifier.begin(makePush(), contentHandler: HandedContent().handler).value

        let push = try #require(seen.current)
        #expect(push.id == "push-1")
        #expect(push.content.title == "New message")
        #expect(push.content.threadIdentifier == "chat-7")
        #expect(push.content.userInfo == ["sealed": "c2VhbGVk", "chat": "7"])
    }

    @Test func noChangeShowsThePushAsItCame() async throws {
        let push = makePush()
        let modifier = PushContentModifier { _ in nil }
        let handed = HandedContent()

        await modifier.begin(push, contentHandler: handed.handler).value

        #expect(handed.only === push.content)
    }

    @Test func aChangeThatFailsShowsThePushAsItCame() async throws {
        let push = makePush()
        let modifier = PushContentModifier { _ in throw TestFailure() }
        let handed = HandedContent()

        await modifier.begin(push, contentHandler: handed.handler).value

        #expect(handed.only === push.content)
    }

    @Test func aPushInAMutedThreadIsDeliveredQuietly() async throws {
        let mutes = MuteList(store: InMemoryKeyValueStore())
        mutes.mute("chat-7")
        let modifier = PushContentModifier(mutes: mutes) { _ in nil }
        let handed = HandedContent()

        await modifier.begin(makePush(), contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.sound == nil)
        #expect(shown.interruptionLevel == .passive)
        #expect(shown.title == "New message")
    }

    @Test func aChangeIntoAMutedThreadIsDeliveredQuietly() async throws {
        let mutes = MuteList(store: InMemoryKeyValueStore())
        mutes.mute("chat-9")
        let modifier = PushContentModifier(mutes: mutes) { push in
            var content = push.content
            content.threadIdentifier = "chat-9"
            return content
        }
        let handed = HandedContent()

        await modifier.begin(makePush(), contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.threadIdentifier == "chat-9")
        #expect(shown.sound == nil)
    }

    @Test func whenTimeRunsOutThePushIsShownAsItCameAndOnlyOnce() async throws {
        let push = makePush()
        let (started, start) = AsyncStream<Void>.makeStream()
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        let modifier = PushContentModifier { _ in
            start.yield()
            for await _ in never {}
            _ = keepWaiting
            return NotificationContent(title: "Too late")
        }
        let handed = HandedContent()

        let changing = modifier.begin(push, contentHandler: handed.handler)
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        modifier.timeWillExpire()
        await changing.value

        #expect(handed.count == 1)
        #expect(handed.only === push.content)
    }

    @Test func whenTimeRunsOutAMutedThreadsPushIsStillQuiet() async throws {
        let mutes = MuteList(store: InMemoryKeyValueStore())
        mutes.mute("chat-7")
        let (started, start) = AsyncStream<Void>.makeStream()
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        let modifier = PushContentModifier(mutes: mutes) { _ in
            start.yield()
            for await _ in never {}
            _ = keepWaiting
            return nil
        }
        let handed = HandedContent()

        let changing = modifier.begin(makePush(), contentHandler: handed.handler)
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        modifier.timeWillExpire()
        await changing.value

        #expect(handed.count == 1)
        #expect(handed.only?.sound == nil)
        #expect(handed.only?.interruptionLevel == .passive)
    }

    @Test func timeRunningOutWithNothingUnderWayDoesNothing() async throws {
        let modifier = PushContentModifier { _ in nil }
        let handed = HandedContent()
        await modifier.begin(makePush(), contentHandler: handed.handler).value

        modifier.timeWillExpire()

        #expect(handed.count == 1)
    }
}

/// What a modifier handed the system, as the system's content handler receives it.
private final class HandedContent: Sendable {
    private let contents = Mutex<[SystemObject<UNNotificationContent>]>([])

    /// The content handler to give the modifier.
    var handler: (UNNotificationContent) -> Void {
        { [self] content in
            contents.withLock { $0.append(SystemObject(content)) }
        }
    }

    /// How many times the handler was called.
    var count: Int {
        contents.withLock { $0.count }
    }

    /// The content handed, when the handler was called exactly once.
    var only: UNNotificationContent? {
        let handed = contents.withLock { $0 }
        return handed.count == 1 ? handed[0].object : nil
    }
}
