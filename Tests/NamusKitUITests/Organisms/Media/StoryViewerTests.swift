import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// People's updates full screen, one item at a time: the viewer moves on by itself as each item plays its time, on
/// and back for a tap or VoiceOver's actions, between people for a swipe, and tells the app while a finger holds it
/// or VoiceOver runs, so nothing moves on then.
@MainActor
struct StoryViewerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = StoryViewerLook

    /// 4 Dec 2026, in the morning.
    static let now = Date(timeIntervalSince1970: 1_796_371_200)

    static func story(_ id: String, _ name: String, items count: Int) -> Story {
        Story(
            id: id,
            name: name,
            items: (0 ..< count).map { Story.Item(id: "\(id)-\($0)", date: now.addingTimeInterval(Double(-$0) * 600)) }
        )
    }

    /// Asha's three updates, none of Kiran's, then Meera's two.
    static let stories = [
        story("asha", "Asha", items: 3), story("kiran", "Kiran", items: 0), story("meera", "Meera", items: 2)
    ]

    /// What the app did: where the viewer moved to, what it said of pausing, and whether it closed.
    @MainActor
    final class Record {
        var position: Story.Position
        var pauses: [Bool] = []
        var dismissed = 0

        init(_ position: Story.Position) {
            self.position = position
        }

        var binding: Binding<Story.Position> {
            Binding { self.position } set: { self.position = $0 }
        }
    }

    static func viewer(
        _ record: Record,
        stories: [Story] = StoryViewerTests.stories,
        width: CGFloat = 390,
        isWaiting: Bool = false
    ) -> some View {
        StoryViewer(stories, position: record.binding, isWaiting: isWaiting) { _, item in
            Text(verbatim: item.id)
        } onPauseChange: {
            record.pauses.append($0)
        } onDismiss: {
            record.dismissed += 1
        }
        .frame(width: width, height: 700)
    }

    // MARK: - Where it moves

    /// The position at `item` of the story `story`.
    static func at(_ story: String, _ item: Int = 0) -> Story.Position {
        Story.Position(story: story, item: item)
    }

    @Test("The next item is the story's next, then the next story with items, then none")
    func next() {
        let stories = Self.stories
        #expect(Self.at("asha", 0).next(in: stories) == Self.at("asha", 1))
        #expect(Self.at("asha", 2).next(in: stories) == Self.at("meera", 0))
        #expect(Self.at("meera", 1).next(in: stories) == nil, "after the last")
        #expect(Self.at("asha", 9).next(in: stories) == Self.at("meera", 0), "past a story's items, from its last")
        #expect(Self.at("asha", 1).next(in: []) == nil, "no story has items")
    }

    /// The app's refresh dropped the story showing, so the viewer showed the first story's first item: when that
    /// played out, the app's step returned nil and the app closed the viewer, where a tap moved on.
    @Test("The app's next and the viewer's tap move on alike from a position the stories don't hold")
    func nextFromUnheld() {
        let stories = Self.stories
        #expect(Self.at("gone", 0).next(in: stories) == Self.at("asha", 1), "from the item it shows, the first")
        #expect(Self.at("kiran", 0).next(in: stories) == Self.at("asha", 1), "a story without items shows the first")
        #expect(Self.at("gone", 3).previous(in: stories) == nil, "the item it shows is the first: none before")
    }

    @Test("The item before is the story's last, then the last item of the story with items before, then none")
    func previous() {
        let stories = Self.stories
        #expect(Self.at("asha", 2).previous(in: stories) == Self.at("asha", 1))
        #expect(Self.at("meera", 0).previous(in: stories) == Self.at("asha", 2))
        #expect(Self.at("asha", 0).previous(in: stories) == nil, "before the first")
        #expect(Self.at("meera", 9).previous(in: stories) == Self.at("meera", 0))
    }

    @Test("A swipe goes to the first item of the next or the previous story with items")
    func stories() {
        let stories = Self.stories
        #expect(Look.story(after: Self.at("asha", 1), in: stories) == Self.at("meera"))
        #expect(Look.story(after: Self.at("meera", 1), in: stories) == nil)
        #expect(Look.story(before: Self.at("meera", 1), in: stories) == Self.at("asha"))
        #expect(Look.story(before: Self.at("asha", 2), in: stories) == nil)
    }

    @Test("It shows the position's item, kept within its story; for a story it doesn't hold, the first with items")
    func shown() throws {
        let stories = Self.stories
        let kept = try #require(Look.shown(Self.at("asha", 7), in: stories))
        #expect(kept.storyIndex == 0 && kept.itemIndex == 2)
        let missing = try #require(Look.shown(Self.at("gone"), in: stories))
        #expect(missing.storyIndex == 0 && missing.itemIndex == 0)
        let empty = try #require(Look.shown(Self.at("kiran"), in: stories))
        #expect(empty.storyIndex == 0, "a story without items shows none: the first with items instead")
        #expect(Look.shown(Self.at("asha"), in: []) == nil)
    }

    // MARK: - What a touch does

    @Test("A tap moves on in the trailing half and back in the leading half, whichever way the language reads")
    func taps() {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            #expect(Look.touch(on: .trailing, moved: .zero, held: .milliseconds(80), direction: direction) == .next)
            #expect(Look.touch(on: .leading, moved: .zero, held: .milliseconds(80), direction: direction) == .previous)
        }
        let wobble = CGSize(width: HitArea.dragDistance / 2, height: 0)
        #expect(Look.touch(on: .trailing, moved: wobble, held: .milliseconds(80), direction: .leftToRight) == .next)
    }

    @Test("A hold of the kit's long press only pauses: letting go moves nowhere")
    func hold() {
        #expect(Look.touch(on: .trailing, moved: .zero, held: LongPress.duration, direction: .leftToRight) == .hold)
        #expect(Look.touch(on: .leading, moved: .zero, held: .seconds(3), direction: .rightToLeft) == .hold)
    }

    @Test("A swipe toward the leading edge goes to the next story, toward the trailing edge back, mirrored")
    func swipes() {
        let far = EdgeSwipeMetrics.threshold + 1
        let left = CGSize(width: -far, height: 4)
        let right = CGSize(width: far, height: -4)
        let held = Duration.milliseconds(200)
        #expect(Look.touch(on: .trailing, moved: left, held: held, direction: .leftToRight) == .nextStory)
        #expect(Look.touch(on: .leading, moved: right, held: held, direction: .leftToRight) == .previousStory)
        #expect(Look.touch(on: .trailing, moved: right, held: held, direction: .rightToLeft) == .nextStory)
        #expect(Look.touch(on: .leading, moved: left, held: held, direction: .rightToLeft) == .previousStory)
    }

    @Test("A swipe down closes; a swipe up, or a drag too short to be a swipe, does nothing")
    func downAndShort() {
        let far = EdgeSwipeMetrics.threshold + 1
        #expect(Look.touch(on: .leading, moved: CGSize(width: 10, height: far), held: .zero, direction: .leftToRight)
            == .dismiss)
        #expect(Look.touch(on: .leading, moved: CGSize(width: 0, height: -far), held: .zero, direction: .leftToRight)
            == .nothing)
        let short = CGSize(width: HitArea.dragDistance * 2, height: 0)
        #expect(Look.touch(on: .trailing, moved: short, held: .zero, direction: .leftToRight) == .nothing)
    }

    /// A person typing a reply under someone's last item lost it: the item played out, the app moved on to the next
    /// person, and the footer, each story's own, went with the half-typed reply and the keyboard.
    @Test("It's paused while a finger is down, a reply is typed, or VoiceOver or Switch Control runs; the app hears it")
    func pauses() {
        #expect(Look.isPaused(isHeld: true, isFooterFocused: false, isAssistiveTechnologyRunning: false))
        #expect(Look.isPaused(isHeld: false, isFooterFocused: true, isAssistiveTechnologyRunning: false))
        #expect(Look.isPaused(isHeld: false, isFooterFocused: false, isAssistiveTechnologyRunning: true))
        #expect(!Look.isPaused(isHeld: false, isFooterFocused: false, isAssistiveTechnologyRunning: false))
        #expect(Look.reportsPause(from: false, to: true))
        #expect(Look.reportsPause(from: true, to: false))
        #expect(Look.reportsPause(from: true, to: true), "the first report, paused from the start")
        #expect(!Look.reportsPause(from: false, to: false), "nothing to say at a start that plays")
    }

    // MARK: - What VoiceOver reads and does

    @Test("It's a group that VoiceOver's escape closes, its item offering Next and Previous by name")
    func accessibility() {
        let values = AppliedAccessibilityReading.values(in: Self.viewer(Record(Self.at("asha"))))
        #expect(values.contains(Look.accessibility))
        #expect(Look.accessibility.element == .container)
        #expect(Look.accessibility.escape != nil)
        #expect(values.contains(Look.itemAccessibility))
        #expect(Look.itemAccessibility.actions.map(\.name.spokenEnglish) == ["Next", "Previous"])
        #expect(values.contains(Look.headerAccessibility), "the name and when, one element")
        #expect(values.contains(Look.touchAccessibility), "the halves a finger taps are left out")
        #expect(Look.touchAccessibility.isHidden)
    }

    @Test("Its bars are the story's items, the current one filling as it plays, read as a page of them")
    func segments() {
        let values = AppliedAccessibilityReading.values(in: Self.viewer(Record(Self.at("asha", 1))))
        #expect(values.contains(PageIndicatorLook.accessibility(page: 1, count: 3)))
    }

    @Test("VoiceOver's Next moves on, and writes it; past the last item it closes, as having played to the end")
    func nextAction() throws {
        let record = Record(Self.at("asha", 2))
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.viewer(record).log(log.log))
        try drawn.performAction(named: "Next")
        #expect(record.position == Self.at("meera", 0))
        #expect(log.written.contains(Written(.info, "advanced source=accessibilityAction")))
        let last = Record(Self.at("meera", 1))
        let lastLog = ComponentLog()
        try DrawnAccessibility(Self.viewer(last).log(lastLog.log)).performAction(named: "Next")
        #expect(last.dismissed == 1)
        #expect(last.position == Self.at("meera", 1), "it stays where it was")
        #expect(lastLog.written.contains(Written(.notice, "dismissed reason=finished")))
    }

    @Test("VoiceOver's Previous goes back, and writes it; at the first item it stays, and writes nothing")
    func previousAction() throws {
        let record = Record(Self.at("meera", 0))
        let log = ComponentLog()
        try DrawnAccessibility(Self.viewer(record).log(log.log)).performAction(named: "Previous")
        #expect(record.position == Self.at("asha", 2))
        #expect(log.written.contains(Written(.info, "wentBack source=accessibilityAction")))
        let first = Record(Self.at("asha", 0))
        let firstLog = ComponentLog()
        try DrawnAccessibility(Self.viewer(first).log(firstLog.log)).performAction(named: "Previous")
        #expect(first.position == Self.at("asha", 0))
        #expect(!firstLog.written.contains { $0.message.hasPrefix("wentBack") })
    }

    @Test("At a position its stories don't hold, it moves from the item it shows, and doesn't close")
    func unheldPosition() throws {
        let record = Record(Self.at("gone", 4))
        try DrawnAccessibility(Self.viewer(record)).performAction(named: "Next")
        #expect(record.position == Self.at("asha", 1))
        #expect(record.dismissed == 0)
        #expect(Look.shown(Self.at("asha", 7), in: Self.stories)?.position == Self.at("asha", 2), "kept in its story")
    }

    @Test("Close, and VoiceOver's escape, close it and say how")
    func closing() throws {
        let record = Record(Self.at("asha"))
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.viewer(record).log(log.log))
        try drawn.activate(named: "Close")
        try drawn.escape { $0 == Look.accessibility }
        #expect(record.dismissed == 2)
        #expect(log.written.filter { $0.message.hasPrefix("dismissed") } == [
            Written(.notice, "dismissed reason=closeButton"),
            Written(.notice, "dismissed reason=escape")
        ])
    }

    @Test("A touch's outcome shows another item, closes or stays, and writes each move; a swipe writes its way")
    func touchOutcomes() {
        let log = ComponentLog()
        let events = StoryViewerEvents(log: log.log)
        let step = { (touch: Look.Touch, position: Story.Position) in
            Look.perform(touch, source: .gesture, from: position, in: Self.stories, events: events)
        }
        #expect(step(.next, Self.at("asha", 1)) == .show(Self.at("asha", 2)))
        #expect(step(.nextStory, Self.at("asha", 2)) == .show(Self.at("meera")))
        #expect(step(.previousStory, Self.at("meera")) == .show(Self.at("asha")))
        #expect(step(.previousStory, Self.at("asha")) == .stay, "no story before the first")
        #expect(step(.hold, Self.at("asha")) == .stay)
        #expect(step(.nothing, Self.at("asha")) == .stay)
        #expect(step(.dismiss, Self.at("asha")) == .close)
        #expect(log.written == [
            Written(.info, "advanced source=gesture"),
            Written(.info, "storySwiped direction=next"),
            Written(.info, "storySwiped direction=previous"),
            Written(.notice, "dismissed reason=swipe")
        ])
    }

    @Test("It writes the story and the item it shows as they appear and change, never a name, a date or an identifier")
    func showing() throws {
        let record = Record(Self.at("asha", 1))
        let log = ComponentLog()
        // Its item bars write their own pages: only the viewer's entries here.
        let written = { log.sink.entries.filter { $0.category == StoryViewerEvents.category }.map(Written.init) }
        let stage = Stage(Self.viewer(record).log(log.log))
        #expect(written() == [Written(.notice, "storyShown index=0"), Written(.debug, "item index=1 count=3")])
        record.position = Self.at("meera", 0)
        stage.show(Self.viewer(record).log(log.log))
        #expect(
            written().suffix(2) == [Written(.notice, "storyShown index=2"), Written(.debug, "item index=0 count=2")]
        )
        for entry in log.sink.entries {
            #expect(!entry.message.contains("asha") && !entry.message.contains("Asha"), "\(entry.message)")
        }
    }
}
