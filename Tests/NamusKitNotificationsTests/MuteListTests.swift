import Foundation
import NamusKitCore
import Synchronization
import Testing
@testable import NamusKitNotifications

@Suite("Mute list")
struct MuteListTests {
    let date = TestDate()
    let store = InMemoryKeyValueStore()

    func makeList() -> MuteList {
        MuteList(store: store, now: date.clock)
    }

    @Test func aThreadMutedUntilADateIsMutedUntilThen() {
        let mutes = makeList()
        let end = date.now.addingTimeInterval(8 * 3_600)

        mutes.mute("chat-7", until: end)

        #expect(mutes.isMuted("chat-7"))
        #expect(mutes.muteEnd(for: "chat-7") == end)
        #expect(!mutes.isMuted("chat-9"))
        date.advance(by: 8 * 3_600 - 1)
        #expect(mutes.isMuted("chat-7"))
        date.advance(by: 1)
        #expect(!mutes.isMuted("chat-7"))
        #expect(mutes.muteEnd(for: "chat-7") == nil)
    }

    @Test func aThreadMutedWithoutADateStaysMutedUntilUnmuted() {
        let mutes = makeList()

        mutes.mute("chat-7")
        date.advance(by: 10 * 365 * 24 * 3_600)

        #expect(mutes.muteEnd(for: "chat-7") == .distantFuture)
        mutes.unmute("chat-7")
        #expect(!mutes.isMuted("chat-7"))
    }

    @Test func mutingUntilADateThatHasPassedUnmutes() {
        let mutes = makeList()
        mutes.mute("chat-7")

        mutes.mute("chat-7", until: date.now)

        #expect(!mutes.isMuted("chat-7"))
        #expect(store.load("notifications.mutes.index") == nil)
    }

    @Test func mutingAgainMovesTheEnd() {
        let mutes = makeList()
        let later = date.now.addingTimeInterval(7 * 24 * 3_600)

        mutes.mute("chat-7", until: date.now.addingTimeInterval(3_600))
        mutes.mute("chat-7", until: later)

        #expect(mutes.muteEnd(for: "chat-7") == later)
    }

    @Test func unmutingAThreadThatIsntMutedDoesNothing() {
        let mutes = makeList()
        mutes.mute("chat-9")

        mutes.unmute("chat-7")

        #expect(mutes.isMuted("chat-9"))
    }

    @Test func mutesLastAcrossLaunches() {
        makeList().mute("chat-7", until: date.now.addingTimeInterval(3_600))

        let relaunched = makeList()

        #expect(relaunched.isMuted("chat-7"))
    }

    @Test func equalIdentifiersMuteAlikeWhicheverWayTheyreWritten() {
        let mutes = makeList()

        mutes.mute("caf\u{E9}")

        #expect(mutes.isMuted("cafe\u{301}"))
        #expect(!mutes.isMuted("Caf\u{E9}"))
    }

    @Test func theStoreHoldsNoThreadIdentifier() {
        let store = RecordingStore()
        let mutes = MuteList(store: store, now: date.clock)

        mutes.mute("chat-with-asha")

        #expect(!store.keys.isEmpty)
        for key in store.keys {
            #expect(!key.contains("asha"))
        }
    }

    /// A process started before the first unlock reads the store as empty. Muting a thread there mustn't unmute the
    /// others once the store can be read again.
    @Test func mutingInAProcessThatReadsTheStoreAsEmptyKeepsTheOtherMutes() {
        let mutes = makeList()
        mutes.mute("chat-1")
        mutes.mute("chat-2", until: date.now.addingTimeInterval(3_600))
        let locked = ReadsEmptyStore(store)
        let beforeUnlock = MuteList(store: locked, now: date.clock)

        beforeUnlock.mute("chat-3")

        let afterUnlock = makeList()
        #expect(afterUnlock.isMuted("chat-1"))
        #expect(afterUnlock.isMuted("chat-2"))
        #expect(afterUnlock.isMuted("chat-3"))
    }

    @Test func unmutingInAProcessThatReadsTheStoreAsEmptyLeavesTheOthersForTheWipe() {
        let mutes = makeList()
        mutes.mute("chat-1")
        mutes.mute("chat-2")
        let beforeUnlock = MuteList(store: ReadsEmptyStore(store), now: date.clock)

        beforeUnlock.unmute("chat-1")

        let afterUnlock = makeList()
        #expect(!afterUnlock.isMuted("chat-1"))
        #expect(afterUnlock.isMuted("chat-2"))
        afterUnlock.removeAll()
        #expect(store.load("notifications.mutes." + ThreadDigest("chat-2").hex) == nil)
    }

    @Test func savedDataThatIsntAMuteMutesNothing() {
        let mutes = makeList()
        mutes.mute("chat-7")
        let entryKey = "notifications.mutes." + ThreadDigest("chat-7").hex
        #expect(store.load(entryKey) != nil)
        let notANumber = Data([1]) + withUnsafeBytes(of: Double.nan.bitPattern.bigEndian) { Data($0) }

        let truncated = MuteList.encode(.now).dropLast()
        let corrupted = [Data(), Data([1, 2, 3]), Data(repeating: 9, count: 9), truncated, notANumber]
        for corrupt in corrupted {
            store.save(corrupt, to: entryKey)
            #expect(!mutes.isMuted("chat-7"))
        }
    }

    @Test func aMuteEndSurvivesSavingExactly() {
        for end in [Date(timeIntervalSince1970: 1_800_000_123.25), .distantFuture, .distantPast] {
            #expect(MuteList.decode(MuteList.encode(end)) == end)
        }
    }

    @Test func removingAllUnmutesEveryThreadAndLeavesNothingSaved() {
        let mutes = makeList()
        mutes.mute("chat-1")
        mutes.mute("chat-2", until: date.now.addingTimeInterval(60))

        mutes.removeAll()

        #expect(!mutes.isMuted("chat-1"))
        #expect(!mutes.isMuted("chat-2"))
        #expect(store.load("notifications.mutes.index") == nil)
        #expect(store.load("notifications.mutes." + ThreadDigest("chat-1").hex) == nil)
    }

    @Test func theWipeStepRemovesEveryMute() async {
        let mutes = makeList()
        mutes.mute("chat-1")
        var registry = Registry()
        mutes.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(steps.map(\.id) == ["notification-mutes"])
        #expect(report.isComplete)
        #expect(!mutes.isMuted("chat-1"))
    }

    @Test func anEndedMuteLeavesTheStoreOnceItsSeen() {
        let mutes = makeList()
        mutes.mute("chat-1", until: date.now.addingTimeInterval(60))
        mutes.mute("chat-2")
        date.advance(by: 61)

        #expect(!mutes.isMuted("chat-1"))

        #expect(store.load("notifications.mutes." + ThreadDigest("chat-1").hex) == nil)
        #expect(store.load("notifications.mutes.index")?.count == ThreadDigest.byteCount)
        #expect(mutes.isMuted("chat-2"))
    }
}

/// A store that keeps every key it was given.
private final class RecordingStore: KeyValueStore {
    private let inner = InMemoryKeyValueStore()
    private let savedKeys = Mutex<Set<String>>([])

    var keys: Set<String> {
        savedKeys.withLock { $0 }
    }

    func load(_ key: String) -> Data? {
        inner.load(key)
    }

    func save(_ data: Data, to key: String) {
        savedKeys.withLock { _ = $0.insert(key) }
        inner.save(data, to: key)
    }

    func remove(_ key: String) {
        inner.remove(key)
    }
}

/// A store that reads as empty but saves through, as the system's defaults can in a process started before the
/// device's first unlock.
private struct ReadsEmptyStore: KeyValueStore {
    let store: any KeyValueStore

    init(_ store: any KeyValueStore) {
        self.store = store
    }

    func load(_ key: String) -> Data? {
        nil
    }

    func save(_ data: Data, to key: String) {
        store.save(data, to: key)
    }

    func remove(_ key: String) {
        store.remove(key)
    }
}
