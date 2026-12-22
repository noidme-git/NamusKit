import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Mute list")
struct MuteListTests {
    let date = TestDate()
    let store = InMemoryFileStore()

    func makeList() -> MuteList {
        MuteList(store: store, now: date.clock)
    }

    @Test func aThreadMutedForAWhileIsMutedUntilItEnds() throws {
        let mutes = makeList()
        let end = date.now.addingTimeInterval(8 * 3_600)

        try mutes.mute("chat-7", for: .eightHours)

        #expect(mutes.isMuted("chat-7"))
        #expect(mutes.muteEnd(for: "chat-7") == end)
        #expect(!mutes.isMuted("chat-9"))
        date.advance(by: 8 * 3_600 - 1)
        #expect(mutes.isMuted("chat-7"))
        date.advance(by: 1)
        #expect(!mutes.isMuted("chat-7"))
        #expect(mutes.muteEnd(for: "chat-7") == nil)
    }

    @Test func aThreadMutedForAWeekEndsSevenDaysOn() throws {
        let mutes = makeList()

        try mutes.mute("chat-7", for: .oneWeek)

        #expect(mutes.muteEnd(for: "chat-7") == date.now.addingTimeInterval(7 * 24 * 3_600))
    }

    @Test func aThreadMutedAlwaysStaysMutedUntilUnmuted() throws {
        let mutes = makeList()

        try mutes.mute("chat-7", for: .always)
        try mutes.mute("chat-8")
        date.advance(by: 10 * 365 * 24 * 3_600)

        #expect(mutes.muteEnd(for: "chat-7") == .distantFuture)
        #expect(mutes.muteEnd(for: "chat-8") == .distantFuture)
        try mutes.unmute("chat-7")
        #expect(!mutes.isMuted("chat-7"))
    }

    /// Decision 1: a person chooses 8 hours, 1 week or always, in that order.
    @Test(arguments: [Duration.zero, .seconds(-60)])
    func mutingForNoTimeOrLessUnmutes(_ duration: Duration) throws {
        let mutes = makeList()
        try mutes.mute("chat-7")

        try mutes.mute("chat-7", for: MuteLength(duration))

        #expect(!mutes.isMuted("chat-7"))
        #expect(try store.contentsOfDirectory(at: "notification-mutes").isEmpty)
    }

    @Test func mutingAgainMovesTheEnd() throws {
        let mutes = makeList()

        try mutes.mute("chat-7", for: MuteLength(.seconds(3_600)))
        try mutes.mute("chat-7", for: .oneWeek)

        #expect(mutes.muteEnd(for: "chat-7") == date.now.addingTimeInterval(7 * 24 * 3_600))
    }

    @Test func unmutingAThreadThatIsntMutedDoesNothing() throws {
        let mutes = makeList()
        try mutes.mute("chat-9")

        try mutes.unmute("chat-7")

        #expect(mutes.isMuted("chat-9"))
    }

    @Test func mutesLastAcrossLaunches() throws {
        try makeList().mute("chat-7", for: MuteLength(.seconds(3_600)))

        let relaunched = makeList()

        #expect(relaunched.isMuted("chat-7"))
    }

    @Test func equalIdentifiersMuteAlikeWhicheverWayTheyreWritten() throws {
        let mutes = makeList()

        try mutes.mute("caf\u{E9}")

        #expect(mutes.isMuted("cafe\u{301}"))
        #expect(!mutes.isMuted("Caf\u{E9}"))
    }

    @Test func theStoreHoldsNoThreadOrPersonIdentifier() throws {
        let mutes = makeList()

        try mutes.mute("chat-with-sam")
        try mutes.mute(.sam)

        let names = try store.contentsOfDirectory(at: "notification-mutes")
        #expect(names.count == 2)
        #expect(names.allSatisfy { !$0.contains("sam") && $0.count == 32 })
    }

    @Test func eachMuteIsAFileOfItsOwnInTheListsDirectory() throws {
        let mutes = MuteList(store: store, directory: "settings/mutes", now: date.clock)

        try mutes.mute("chat-1")
        try mutes.mute("chat-2")
        try mutes.mute(.sam)

        #expect(try store.contentsOfDirectory(at: "settings/mutes").count == 3)
        #expect(try store.load(mutes.path(for: .thread("chat-1"))) == MuteList.encode(.distantFuture))
    }

    /// Two processes, the app and its notification service extension, each with its own list on one store: neither
    /// can overwrite the other's mutes, and removing every mute from either removes them all.
    @Test func listsSharingAStoreSeeEachOthersMutesAndRemoveThemAll() throws {
        let app = makeList()
        let serviceExtension = makeList()
        try app.mute("chat-1")
        try serviceExtension.mute("chat-3", for: MuteLength(.seconds(60)))
        try app.mute("chat-2")
        try app.mute(.sam, for: .oneWeek)

        #expect(serviceExtension.isMuted("chat-1"))
        #expect(app.isMuted("chat-3"))
        #expect(serviceExtension.isMuted(.sam))
        try app.removeAll()

        for thread in ["chat-1", "chat-2", "chat-3"] {
            #expect(!serviceExtension.isMuted(thread))
        }
        #expect(!serviceExtension.isMuted(.sam))
        #expect(try store.contentsOfDirectory(at: "").isEmpty)
    }

    // MARK: People

    @Test func aPersonMutedForAWhileIsMutedUntilItEnds() throws {
        let mutes = makeList()

        try mutes.mute(.ada, for: .eightHours)

        #expect(mutes.isMuted(.ada))
        #expect(mutes.muteEnd(for: .ada) == date.now.addingTimeInterval(8 * 3_600))
        #expect(!mutes.isMuted(.sam))
        date.advance(by: 8 * 3_600)
        #expect(!mutes.isMuted(.ada))
        #expect(mutes.muteEnd(for: .ada) == nil)
    }

    @Test func aPersonMutedAlwaysStaysMutedUntilUnmuted() throws {
        let mutes = makeList()
        try mutes.mute(.sam)

        try mutes.mute(.ada)
        date.advance(by: 10 * 365 * 24 * 3_600)

        #expect(mutes.muteEnd(for: .ada) == .distantFuture)
        try mutes.unmute(.ada)
        #expect(!mutes.isMuted(.ada))
        #expect(mutes.isMuted(.sam))
    }

    @Test func mutingAPersonForNoTimeUnmutesThem() throws {
        let mutes = makeList()
        try mutes.mute(.ada)

        try mutes.mute(.ada, for: MuteLength(.zero))

        #expect(!mutes.isMuted(.ada))
    }

    @Test func aThreadAndAPersonWithTheSameTextAreMutedApart() throws {
        let mutes = makeList()
        let ada = PersonID.ada

        try mutes.mute(ada.rawValue)

        #expect(!mutes.isMuted(ada))
        try mutes.mute(ada, for: .eightHours)
        try mutes.unmute(ada.rawValue)
        #expect(mutes.isMuted(ada))
        #expect(!mutes.isMuted(ada.rawValue))
    }

    /// Decision 1: a person's mute covers every conversation with them, whatever its thread, such as their own and
    /// one about a subject; a notification names its person.
    @Test func aPersonsMuteCoversEveryNotificationThatNamesThem() throws {
        let mutes = makeList()

        try mutes.mute(.ada, for: .oneWeek)

        #expect(mutes.effect(on: .message(thread: "chat-ada", person: .ada)) == .holdBack)
        #expect(mutes.effect(on: .message(thread: "about-ada-bike", person: .ada)) == .holdBack)
        #expect(mutes.effect(on: .message(thread: nil, person: .ada)) == .holdBack)
        #expect(mutes.effect(on: .message(thread: "chat-ada")) == .deliver)
        #expect(mutes.effect(on: .message(thread: "chat-sam", person: .sam)) == .deliver)
    }

    @Test func aNotificationInAMutedThreadIsMutedWhoeverItNames() throws {
        let mutes = makeList()

        try mutes.mute("chat-7")

        #expect(mutes.effect(on: .message(thread: "chat-7", person: .sam)) == .holdBack)
        #expect(mutes.effect(on: .message(thread: "chat-9", person: .sam)) == .deliver)
    }

    @Test func savedDataThatIsntAMuteMutesNothing() throws {
        let mutes = makeList()
        try mutes.mute("chat-7")
        let path = mutes.path(for: .thread("chat-7"))
        let notANumber = Data([1]) + withUnsafeBytes(of: Double.nan.bitPattern.bigEndian) { Data($0) }
        let truncated = MuteList.encode(.now).dropLast()
        let tooLong = MuteList.encode(.now) + [0]
        let newerFormat = Data([2]) + MuteList.encode(.now).dropFirst()

        let garbage = [Data(), Data([1, 2, 3]), Data(repeating: 9, count: 9)]
        let corrupted = garbage + [truncated, tooLong, notANumber, newerFormat]
        for corrupt in corrupted {
            try store.save(corrupt, to: path)
            #expect(!mutes.isMuted("chat-7"))
        }
    }

    @Test func aMuteEndSurvivesSavingExactly() {
        for end in [Date(timeIntervalSince1970: 1_800_000_123.25), .distantFuture, .distantPast] {
            #expect(MuteList.decode(MuteList.encode(end)) == end)
        }
    }

    @Test func aMuteThatCantBeReadCountsAsNotMuted() throws {
        let locked = UnreadableFileStore()
        let mutes = MuteList(store: locked, now: date.clock)

        #expect(!mutes.isMuted("chat-7"))
        #expect(throws: CoreError.self) { try mutes.mute("chat-7") }
    }

    @Test func removingAllUnmutesEveryThreadAndLeavesNothingSaved() throws {
        let mutes = makeList()
        try mutes.mute("chat-1")
        try mutes.mute("chat-2", for: MuteLength(.seconds(60)))

        try mutes.removeAll()

        #expect(!mutes.isMuted("chat-1"))
        #expect(!mutes.isMuted("chat-2"))
        #expect(try store.contentsOfDirectory(at: "").isEmpty)
    }

    @Test func theWipeStepRemovesEveryMute() async throws {
        let mutes = makeList()
        try mutes.mute("chat-1")
        var registry = Registry()
        mutes.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(steps.map(\.id) == ["notification-mutes"])
        #expect(report.isComplete)
        #expect(!mutes.isMuted("chat-1"))
    }

    @Test func theWipeStaysPendingWhenTheMutesCantBeRemoved() async {
        let mutes = MuteList(store: UnreadableFileStore(), now: date.clock)
        var registry = Registry()
        mutes.register(into: &registry)
        let journal = InMemoryKeyValueStore()
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: journal)

        let report = await wipe.run()

        #expect(report.failures.map(\.stepID) == ["notification-mutes"])
        #expect(wipe.isPending)
    }

    @Test func anEndedMuteLeavesTheStoreOnceItsSeen() throws {
        let mutes = makeList()
        try mutes.mute("chat-1", for: MuteLength(.seconds(60)))
        try mutes.mute("chat-2")
        date.advance(by: 61)

        #expect(!mutes.isMuted("chat-1"))

        #expect(try store.load(mutes.path(for: .thread("chat-1"))) == nil)
        #expect(try store.contentsOfDirectory(at: "notification-mutes").count == 1)
        #expect(mutes.isMuted("chat-2"))
    }
}

/// A file store that can't be read or written, as one protected until the first unlock is before it.
private struct UnreadableFileStore: FileStore {
    func load(_ path: String) throws -> Data? {
        throw CoreError.deviceLocked
    }

    func save(_ data: Data, to path: String) throws {
        throw CoreError.deviceLocked
    }

    func remove(_ path: String) throws {
        throw CoreError.deviceLocked
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        throw CoreError.deviceLocked
    }

    func removeAll() throws {
        throw CoreError.deviceLocked
    }
}
