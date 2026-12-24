import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A story viewer playing on its own: each item shows for its time on the view's clock, its bar filling, then the
/// viewer moves on, past the last item closing; a pause, or the app's item waiting, keeps the time played; Reduce
/// Motion, VoiceOver or Switch Control, and a scene that isn't in front hold it still; only the item showing moves the
/// viewer on as it plays out; and each person's items come in from the way the viewer went.
extension StoryViewerTests {
    /// The viewer at `record`'s position, drawn with the view's clock on `clock`, in a scene in front of the person
    /// unless `scenePhase` says otherwise: drawn to an image, a view is in no scene, which reads as the background.
    static func timed(
        _ record: Record,
        clock: ManualClock,
        accessibility: ForcedAccessibility = [],
        isAssistiveTechnologyRunning: Bool = false,
        isWaiting: Bool = false,
        scenePhase: ScenePhase = .active,
        log: Log = .disabled
    ) -> some View {
        viewer(record, isWaiting: isWaiting)
            .environment(\.viewClock, ViewClock(clock))
            .environment(\.forcedAccessibility, accessibility)
            .environment(\.assistiveTechnologyOverride, isAssistiveTechnologyRunning)
            .environment(\.scenePhase, scenePhase)
            .log(log)
    }

    @Test("It plays only while nothing pauses it, its item isn't waiting, motion isn't reduced, and it's in front")
    func plays() {
        func plays(
            isPaused: Bool = false,
            isWaiting: Bool = false,
            reducesMotion: Bool = false,
            scenePhase: ScenePhase = .active
        ) -> Bool {
            StoryViewerLook.plays(
                isPaused: isPaused,
                isWaiting: isWaiting,
                reducesMotion: reducesMotion,
                scenePhase: scenePhase
            )
        }
        #expect(plays())
        #expect(!plays(isPaused: true), "held, typed under, or read by VoiceOver or Switch Control")
        #expect(!plays(isWaiting: true), "the app's video loads or buffers")
        #expect(!plays(reducesMotion: true), "Reduce Motion holds it still")
        #expect(!plays(scenePhase: .inactive), "behind the app switcher")
        #expect(!plays(scenePhase: .background))
    }

    @Test("An item's bar fills evenly with the time it played, full at its end; one of no length stays, empty")
    func share() {
        #expect(StoryViewerLook.share(played: .zero, of: .seconds(5)) == 0)
        #expect(StoryViewerLook.share(played: .seconds(2), of: .seconds(5)) == 0.4)
        #expect(StoryViewerLook.share(played: .seconds(7), of: .seconds(5)) == 1, "never past full")
        #expect(StoryViewerLook.share(played: .zero, of: .zero) == 0, "it stays, as a held item does")
    }

    @Test("There's a wait for the item showing only while it plays, and none for an item of no length")
    func waits() {
        let item = StoryViewerLook.ItemKey(story: "asha", item: "asha-0")
        #expect(StoryViewerLook.playing(item, duration: .seconds(5), plays: true).duration == .seconds(5))
        #expect(StoryViewerLook.playing(item, duration: .seconds(5), plays: false).duration == nil)
        #expect(StoryViewerLook.playing(item, duration: .zero, plays: true).duration == nil, "it stays until a tap")
    }

    @Test("An item that plays to its end moves on as a tap would; the last one closes, written as played out")
    func playedOut() {
        let log = ComponentLog()
        let events = StoryViewerEvents(log: log.log)
        let stories = Self.stories
        let ashasLast = StoryViewerLook.ItemKey(story: "asha", item: "asha-2")
        let next = StoryViewerLook.playedOut(ashasLast, from: Self.at("asha", 2), in: stories, events: events)
        #expect(next == .show(Self.at("meera")))
        let meerasLast = StoryViewerLook.ItemKey(story: "meera", item: "meera-1")
        #expect(StoryViewerLook.playedOut(meerasLast, from: Self.at("meera", 1), in: stories, events: events) == .close)
        #expect(log.written == [Written(.debug, "playedOut"), Written(.notice, "dismissed reason=playedOut")])
    }

    /// The viewer moved on from whatever it showed when any bars played out: a person swiped to the next person with
    /// a moment left on an item, the old page's bars ended as it faded out, and the new person's first item was
    /// skipped.
    @Test("An item that plays out moves the viewer on only while it shows; one the viewer left moves nothing")
    func stalePlayedOut() {
        let log = ComponentLog()
        let events = StoryViewerEvents(log: log.log)
        let left = StoryViewerLook.ItemKey(story: "asha", item: "asha-2")
        #expect(StoryViewerLook.playedOut(left, from: Self.at("meera"), in: Self.stories, events: events) == .stay)
        let earlier = StoryViewerLook.ItemKey(story: "meera", item: "meera-0")
        let step = StoryViewerLook.playedOut(earlier, from: Self.at("meera", 1), in: Self.stories, events: events)
        #expect(step == .stay, "an item the viewer moved on from")
        #expect(log.written.isEmpty, "nothing moved")
    }

    @Test("A person's items come in from the trailing edge as the viewer moves on, from the leading edge going back")
    func entryEdge() {
        #expect(StoryViewerLook.entryEdge(from: 0, to: 2) == .trailing)
        #expect(StoryViewerLook.entryEdge(from: 2, to: 0) == .leading)
        #expect(StoryViewerLook.entryEdge(from: nil, to: 1) == .trailing, "the first person shown")
        #expect(StoryViewerLook.entryEdge(from: 1, to: 1) == .trailing)
    }

    @Test("A story item shows for five seconds unless the app gives its time, such as a video's length")
    func itemDuration() {
        #expect(Story.Item(id: "photo", date: Self.now).duration == .seconds(5))
        #expect(Story.Item(id: "video", date: Self.now, duration: .seconds(12)).duration == .seconds(12))
    }

    // No time limit, as with the kit's other drawn tests on the view's clock: in the whole suite these tests wait their
    // turn on the main actor behind every other test's drawing, so their time measures the suite, not the viewer.
    @Test("Drawn, each item plays its time on the view's clock and the viewer moves on; past the last it closes")
    func playsOnTheViewsClock() async throws {
        let clock = ManualClock()
        let record = Record(Self.at("meera"))
        let log = ComponentLog()
        let stage = Stage(Self.timed(record, clock: clock, log: log.log))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        await settle()
        try #require(record.position == Self.at("meera"), "not before its five seconds")
        clock.advance(by: .seconds(1))
        await settle()
        #expect(record.position == Self.at("meera", 1))
        stage.show(Self.timed(record, clock: clock, log: log.log))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        #expect(record.dismissed == 1, "past the last item it closes")
        #expect(log.written.contains(Written(.notice, "dismissed reason=playedOut")))
        #expect(!log.written.contains { $0.message.hasPrefix("advanced") }, "the clock's moves aren't a person's")
    }

    @Test("A pause keeps the time an item played, and it plays on from there once nothing holds it")
    func pauseKeepsTheTimePlayed() async throws {
        let clock = ManualClock()
        let record = Record(Self.at("meera"))
        let stage = Stage(Self.timed(record, clock: clock))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        await settle()
        stage.show(Self.timed(record, clock: clock, isAssistiveTechnologyRunning: true))
        await settle()
        #expect(clock.sleeperCount == 0, "nothing waits while it's paused")
        clock.advance(by: .seconds(10))
        await settle()
        try #require(record.position == Self.at("meera"), "a pause holds it")
        stage.show(Self.timed(record, clock: clock))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await settle()
        #expect(record.position == Self.at("meera", 1), "two seconds more finish its five")
    }

    /// The app couldn't hold an item that wasn't ready: a video stalled on a slow connection, its bar kept filling, and
    /// the viewer moved on before the video had played.
    @Test("While the app's item waits, as a video buffers, its time holds, and plays on from there once it's ready")
    func waitingHoldsTheTime() async throws {
        let clock = ManualClock()
        let record = Record(Self.at("meera"))
        let stage = Stage(Self.timed(record, clock: clock))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        await settle()
        stage.show(Self.timed(record, clock: clock, isWaiting: true))
        await settle()
        #expect(clock.sleeperCount == 0, "nothing waits while the item can't play")
        clock.advance(by: .seconds(10))
        await settle()
        try #require(record.position == Self.at("meera"), "a waiting item holds")
        #expect(record.pauses.isEmpty, "the wait is the app's own: the viewer doesn't tell it back")
        stage.show(Self.timed(record, clock: clock))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        await settle()
        #expect(record.position == Self.at("meera", 1), "two seconds more finish its five")
    }

    @Test("A move a person or the app makes starts the next item's time afresh")
    func moveStartsAfresh() async throws {
        let clock = ManualClock()
        let record = Record(Self.at("asha"))
        let stage = Stage(Self.timed(record, clock: clock))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        await settle()
        let started = clock.startedSleepCount
        record.position = Self.at("asha", 1)
        stage.show(Self.timed(record, clock: clock))
        await clock.waitForStartedSleeps(count: started + 1)
        clock.advance(by: .seconds(4))
        await settle()
        try #require(record.position == Self.at("asha", 1), "its five seconds start as it shows")
        clock.advance(by: .seconds(1))
        await settle()
        #expect(record.position == Self.at("asha", 2))
    }

    @Test(
        "Under Reduce Motion, where VoiceOver or Switch Control runs, or with its app not in front, it starts no wait",
        arguments: [
            (ForcedAccessibility.reducesMotion, false, ScenePhase.active),
            (ForcedAccessibility(), true, ScenePhase.active),
            (ForcedAccessibility(), false, ScenePhase.inactive),
            (ForcedAccessibility(), false, ScenePhase.background)
        ]
    )
    func stillWithoutAWait(accessibility: ForcedAccessibility, isRunning: Bool, scenePhase: ScenePhase) async {
        let clock = ManualClock()
        let record = Record(Self.at("meera"))
        let still = Stage(
            Self.timed(
                record,
                clock: clock,
                accessibility: accessibility,
                isAssistiveTechnologyRunning: isRunning,
                scenePhase: scenePhase
            )
        )
        await settle()
        // The stage stays drawn through the check: a wait that started, then went with the drawing, would leave no
        // sleeper either.
        withExtendedLifetime(still) {
            #expect(clock.sleeperCount == 0)
        }
        #expect(record.position == Self.at("meera"))
    }
}
