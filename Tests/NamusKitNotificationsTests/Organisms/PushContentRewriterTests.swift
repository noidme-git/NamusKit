import Foundation
import NamusKitCore
import Synchronization
import Testing
import UserNotifications
@testable import NamusKitNotifications

@Suite("Rewriting pushes in a notification service extension", .timeLimit(.minutes(1)))
struct PushContentRewriterTests {
    /// A push as a server sends one: words that name no one, its own sound, and a sealed message in its user info.
    func makePush(id: String = "push-1", thread: String = "chat-7") -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "New message"
        content.threadIdentifier = thread
        content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "chime.caf"))
        content.userInfo = [
            "aps": ["mutable-content": 1],
            "sealed": "c2VhbGVk",
            "chat": "7",
            "mentions": ["ada", "sam"],
            "unread": 3
        ]
        return UNNotificationRequest(identifier: id, content: content, trigger: nil)
    }

    @Test func theChangeIsShownAndWhatItLeftAloneStaysAsThePushHadIt() async throws {
        let push = makePush()
        let rewriter = PushContentRewriter { push in
            var content = push.content
            content.title = "Sam"
            content.body = "Lunch?"
            content.userInfo["sealed"] = nil
            content.userInfo["sender"] = "sam"
            return content
        }
        let handed = HandedContent()

        await rewriter.begin(push, contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.title == "Sam")
        #expect(shown.body == "Lunch?")
        #expect(shown.threadIdentifier == "chat-7")
        #expect(shown.sound == push.content.sound)
        #expect(shown.sound != UNNotificationSound.default)
        #expect(shown.userInfo["aps"] != nil)
        #expect(shown.userInfo["sealed"] == nil)
        #expect(shown.userInfo["sender"] as? String == "sam")
        #expect(shown.userInfo["chat"] as? String == "7")
        #expect(shown.userInfo["mentions"] as? [String] == ["ada", "sam"])
    }

    @Test func nestedValuesCanBeChanged() async throws {
        let rewriter = PushContentRewriter { push in
            var content = push.content
            content.userInfo["mentions"] = ["ada"]
            content.userInfo["thread"] = ["id": "chat-7", "muted": false]
            return content
        }
        let handed = HandedContent()

        await rewriter.begin(makePush(), contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.userInfo["mentions"] as? [String] == ["ada"])
        let thread = try #require(shown.userInfo["thread"] as? [String: Any])
        #expect(thread["id"] as? String == "chat-7")
        #expect(thread["muted"] as? Bool == false)
        #expect(shown.userInfo["aps"] != nil)
    }

    @Test func theChangeSeesThePushAsItCame() async throws {
        let seen = Locked<NotificationRequest?>(nil)
        let rewriter = PushContentRewriter { push in
            seen.set(push)
            return nil
        }

        await rewriter.begin(makePush(), contentHandler: HandedContent().handler).value

        let push = try #require(seen.current)
        #expect(push.id == "push-1")
        #expect(push.content.title == "New message")
        #expect(push.content.threadIdentifier == "chat-7")
        #expect(push.content.userInfo == ["sealed": "c2VhbGVk", "chat": "7", "mentions": ["ada", "sam"], "unread": 3])
    }

    @Test func noChangeShowsThePushAsItCame() async throws {
        let push = makePush()
        let rewriter = PushContentRewriter { _ in nil }
        let handed = HandedContent()

        await rewriter.begin(push, contentHandler: handed.handler).value

        #expect(handed.only === push.content)
    }

    @Test func aChangeThatFailsShowsThePushAsItCame() async throws {
        let push = makePush()
        let rewriter = PushContentRewriter { _ in throw TestFailure() }
        let handed = HandedContent()

        await rewriter.begin(push, contentHandler: handed.handler).value

        #expect(handed.only === push.content)
    }

    @Test func aPushInAMutedThreadIsDeliveredQuietly() async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute("chat-7")
        let rewriter = PushContentRewriter(mutes: mutes) { _ in nil }
        let handed = HandedContent()

        await rewriter.begin(makePush(), contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.sound == nil)
        #expect(shown.interruptionLevel == .passive)
        #expect(shown.title == "New message")
    }

    @Test(arguments: [UNNotificationInterruptionLevel.critical, .timeSensitive])
    func aCriticalOrTimeSensitivePushInAMutedThreadGetsThroughWithItsSound(level: UNNotificationInterruptionLevel)
        async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute("chat-7")
        let rewriter = PushContentRewriter(mutes: mutes) { _ in nil }
        let push = makePush()
        let content = try #require(push.content.mutableCopy() as? UNMutableNotificationContent)
        content.interruptionLevel = level
        content.sound = .defaultCritical
        let urgent = UNNotificationRequest(identifier: push.identifier, content: content, trigger: nil)
        let handed = HandedContent()

        await rewriter.begin(urgent, contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.interruptionLevel == level)
        #expect(shown.sound == UNNotificationSound.defaultCritical)
    }

    @Test func aMutePolicyCanHoldBackEvenATimeSensitivePushButNeverACriticalOne() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), policy: MutePolicy { _ in .holdBack })
        try mutes.mute("chat-7")
        let rewriter = PushContentRewriter(mutes: mutes) { push in
            var content = push.content
            content.interruptionLevel = push.id == "critical" ? .critical : .timeSensitive
            return content
        }
        let critical = HandedContent()
        let timeSensitive = HandedContent()

        await rewriter.begin(makePush(id: "critical"), contentHandler: critical.handler).value
        await rewriter.begin(makePush(id: "time-sensitive"), contentHandler: timeSensitive.handler).value

        #expect(critical.only?.interruptionLevel == .critical)
        #expect(critical.only?.sound != nil)
        #expect(timeSensitive.only?.interruptionLevel == .passive)
        #expect(timeSensitive.only?.sound == nil)
    }

    @Test func aChangeIntoAMutedThreadIsDeliveredQuietly() async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute("chat-9")
        let rewriter = PushContentRewriter(mutes: mutes) { push in
            var content = push.content
            content.threadIdentifier = "chat-9"
            return content
        }
        let handed = HandedContent()

        await rewriter.begin(makePush(), contentHandler: handed.handler).value

        let shown = try #require(handed.only)
        #expect(shown.threadIdentifier == "chat-9")
        #expect(shown.sound == nil)
    }

    @Test func aChangeNamingAMutedPersonIsDeliveredQuietlyInAnyThread() async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute(.ada)
        let rewriter = PushContentRewriter(mutes: mutes) { push in
            var content = push.content
            content.person = push.id == "from-ada" ? .ada : .sam
            return content
        }
        let fromAda = HandedContent()
        let fromSam = HandedContent()

        await rewriter.begin(makePush(id: "from-ada", thread: "about-ada-bike"), contentHandler: fromAda.handler).value
        await rewriter.begin(makePush(id: "from-sam", thread: "about-ada-bike"), contentHandler: fromSam.handler).value

        #expect(fromAda.only?.interruptionLevel == .passive)
        #expect(fromAda.only?.sound == nil)
        #expect(fromSam.only?.interruptionLevel == .active)
        #expect(fromSam.only?.sound != nil)
    }

    @Test func aPushWhosePayloadNamesAMutedPersonArrivesQuietlyUnchanged() async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute(.ada)
        let rewriter = PushContentRewriter(mutes: mutes) { _ in nil }
        let push = makePush()
        let content = try #require(push.content.mutableCopy() as? UNMutableNotificationContent)
        content.userInfo["notifications.person"] = PersonID.ada.rawValue
        let handed = HandedContent()

        await rewriter.begin(
            UNNotificationRequest(identifier: push.identifier, content: content, trigger: nil),
            contentHandler: handed.handler
        ).value

        let shown = try #require(handed.only)
        #expect(shown.interruptionLevel == .passive)
        #expect(shown.sound == nil)
        #expect(shown.title == "New message")
    }

    @Test func whenTimeRunsOutThePushIsShownAsItCameAndOnlyOnce() async throws {
        let push = makePush()
        let (started, start) = AsyncStream<Void>.makeStream()
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        let rewriter = PushContentRewriter { _ in
            start.yield()
            for await _ in never {}
            _ = keepWaiting
            return NotificationContent(title: "Too late")
        }
        let handed = HandedContent()

        let changing = rewriter.begin(push, contentHandler: handed.handler)
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        rewriter.deliverUnchanged()
        await changing.value

        #expect(handed.count == 1)
        #expect(handed.only === push.content)
    }

    @Test func whenTimeRunsOutAMutedThreadsPushIsStillQuiet() async throws {
        let mutes = MuteList(store: InMemoryFileStore())
        try mutes.mute("chat-7")
        let (started, start) = AsyncStream<Void>.makeStream()
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        let rewriter = PushContentRewriter(mutes: mutes) { _ in
            start.yield()
            for await _ in never {}
            _ = keepWaiting
            return nil
        }
        let handed = HandedContent()

        let changing = rewriter.begin(makePush(), contentHandler: handed.handler)
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        rewriter.deliverUnchanged()
        await changing.value

        #expect(handed.count == 1)
        #expect(handed.only?.sound == nil)
        #expect(handed.only?.interruptionLevel == .passive)
    }

    @Test func timeRunningOutWithNothingUnderWayDoesNothing() async throws {
        let rewriter = PushContentRewriter { _ in nil }
        let handed = HandedContent()
        await rewriter.begin(makePush(), contentHandler: handed.handler).value

        rewriter.deliverUnchanged()

        #expect(handed.count == 1)
    }
}

/// What a rewriter handed the system, as the system's content handler receives it.
final class HandedContent: Sendable {
    private let contents = Mutex<[SystemObject<UNNotificationContent>]>([])

    /// The content handler to give the rewriter.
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
