import Foundation
import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// People's updates: the person's own first, then the recent and the viewed; when each person last posted, as the kit's
/// timestamps write it; opening a person's updates where they left off; each update marked seen as it shows; the
/// person's own with how many viewed them; the viewer moving on by itself; what it writes, and its drawing in both
/// directions.
@MainActor
struct UpdatesPageTests {
    private static let now = SampleChats.moment

    /// The words no entry may carry: the people's names, and what each update shows.
    private static var privateWords: [String] {
        PageChecks.chatWords + UpdatesFeed(.unseen, now: now).captions.values
    }

    @Test("The person's own updates lead; then those with any not seen, the latest first; then those all seen")
    func sections() {
        let feed = UpdatesFeed(.unseen, now: Self.now)
        #expect(feed.own.id == UpdatesFeed.ownID)
        #expect(feed.recent.map(\.id) == ["c102", "c101"])
        #expect(feed.viewed.map(\.id) == ["c103"])
        // Each ring has an arc for each update, in the order posted, filled where it's not seen yet.
        #expect(feed.ring(of: SampleChats.contact("c101").id) == .segments(seen: [true, false]))
        #expect(feed.ring(of: "c102") == .segments(seen: [false]))
        #expect(feed.ring(of: "c103") == .segments(seen: [true, true]))
        // A person's own updates are theirs, so their ring has nothing new.
        #expect(feed.ring(of: UpdatesFeed.ownID) == .segments(seen: [true, true]))
        let seen = UpdatesFeed(.seen, now: Self.now)
        #expect(seen.recent.isEmpty)
        #expect(seen.viewed.map(\.id) == ["c102", "c101", "c103"])
    }

    /// Each row said "now": it formatted the posted date with a style anchored to that same date.
    @Test("Each person's row is given the moment of their latest update, under their name")
    func posted() throws {
        let feed = UpdatesFeed(.unseen, now: Self.now)
        let story = try #require(feed.recent.first { $0.id == "c101" })
        #expect(feed.latest(of: story) == Self.now.addingTimeInterval(-40 * 60), "posted 40 minutes before")
        let row = UpdatesRow(story: story, ring: feed.ring(of: story.id), latest: feed.latest(of: story)) {}
        #expect(WebsiteGallery.shownWords(in: row.body).first == story.name)
        let rows = PageChecks.stored(UpdatesRow.self, in: UpdatesPage(state: .unseen, now: Self.now).body)
        #expect(!rows.isEmpty)
        #expect(rows.allSatisfy { $0.latest == feed.latest(of: $0.story) })
    }

    /// The rows wrote how long ago themselves, counted to the moment the page opened, so the words never moved on, and
    /// VoiceOver heard them in place of the full date and time every other timestamp reads.
    @Test("Each person's row says when they last posted as the kit's timestamps do, which VoiceOver reads in full")
    func postedReading() throws {
        let feed = UpdatesFeed(.unseen, now: Self.now)
        let story = try #require(feed.recent.first { $0.id == "c101" })
        let latest = feed.latest(of: story)
        let calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        let locale = Locale(identifier: "en_IN")
        let applied = AppliedAccessibilityReading.values(
            in: UpdatesRow(story: story, ring: feed.ring(of: story.id), latest: latest) {}
                .environment(\.calendar, calendar)
                .environment(\.timeZone, utc)
                .environment(\.locale, locale)
        )
        let posted = TimestampMoment(date: latest, now: Self.now, calendar: calendar, timeZone: utc, locale: locale)
        #expect(applied.contains(TimestampFormat.accessibility(.relative, at: posted)))
    }

    @Test("Opening a person's updates starts at the first not seen; each shown is seen; seen through, they're viewed")
    func opening() throws {
        var feed = UpdatesFeed(.unseen, now: Self.now)
        #expect(feed.position == nil)
        feed.open("c101")
        #expect(feed.position == Story.Position(story: "c101", item: 1))
        #expect(feed.ring(of: "c101") == .segments(seen: [true, true]))
        // The viewer goes through the others' updates as the list showed them when it opened.
        #expect(feed.viewing.map(\.id) == ["c102", "c101", "c103"])
        let next = try #require(feed.position?.next(in: feed.viewing))
        feed.show(next)
        #expect(feed.position == Story.Position(story: "c103", item: 0))
        feed.close()
        #expect(feed.position == nil)
        #expect(feed.recent.map(\.id) == ["c102"])
        #expect(feed.viewed.map(\.id) == ["c101", "c103"])
        // Someone seen through starts again at their first.
        feed.open("c103")
        #expect(feed.position == Story.Position(story: "c103", item: 0))
    }

    @Test("The person's own updates open on the first, alone, each with how many people viewed it")
    func yours() {
        let feed = UpdatesFeed(.yours, now: Self.now)
        #expect(feed.position == Story.Position(story: UpdatesFeed.ownID, item: 0))
        #expect(feed.viewing.map(\.id) == [UpdatesFeed.ownID])
        #expect(feed.own.items.map { feed.viewers(of: $0.id) } == [12, 3])
        #expect(feed.viewers(of: "c101-0") == nil, "only the person's own updates show who viewed them")
    }

    // No time limit, as with the kit's other drawn tests on the view's clock: in the whole suite this test waits its
    // turn on the main actor behind every other test's drawing, so its time measures the suite, not the page.
    @Test("Open, the viewer moves on by itself as an update plays its time, and the update it moves to is seen")
    func playsOn() async {
        let clock = ManualClock()
        var opened = UpdatesFeed(.unseen, now: Self.now)
        opened.open("c101")
        // At the first of the person's two, so the move stays with them: the page's part is to follow it and mark it
        // seen; the step from one person to the next is the viewer's own, checked in its suite.
        opened.show(Story.Position(story: "c101", item: 0))
        let feed = HeldValue(opened)
        let stage = Stage(
            UpdatesViewer(feed: feed.binding)
                .environment(\.viewClock, ViewClock(clock))
                .environment(\.assistiveTechnologyOverride, false)
                .environment(\.scenePhase, .active)
                .frame(width: 390, height: 700)
        )
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        withExtendedLifetime(stage) {
            #expect(feed.value.position == Story.Position(story: "c101", item: 1))
            #expect(feed.value.ring(of: "c101") == .segments(seen: [true, true]), "the update it moved to is seen")
        }
    }

    @Test("The viewer's footer shows how many viewed the person's own update, and nothing under anyone else's")
    func footer() {
        let yours = UpdatesFeed(.yours, now: Self.now)
        #expect(UpdatesViewerFooter.words(viewers: yours.viewers(of: "me-0")) == "Viewed by 12")
        #expect(UpdatesViewerFooter.words(viewers: nil) == nil)
    }

    @Test(
        "Each state is drawn in the list template, and nothing written carries a name or what an update shows",
        arguments: UpdatesState.allCases
    )
    func states(state: UpdatesState) {
        let entries = PageChecks.entries(of: NavigationStack { UpdatesPage(state: state, now: Self.now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.privateWords)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: UpdatesState.allCases)
    func draws(state: UpdatesState) throws {
        try PhoneScreen.expectDraws(UpdatesPage(state: state, now: Self.now))
    }

    @Test("Each opened state's viewer draws inside a phone's screen, in both directions")
    func viewerDraws() throws {
        for state in [UpdatesState.yours, .playing] {
            try PhoneScreen.expectDraws(UpdatesViewer(feed: .constant(UpdatesFeed(state, now: Self.now))))
        }
    }
}
