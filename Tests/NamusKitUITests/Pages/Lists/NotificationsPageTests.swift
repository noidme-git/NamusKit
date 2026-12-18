import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What happened, newest first: the last day's entries apart from the rest, read and unread, one about several
/// people, opening, deleting and marking all read, the Delete action VoiceOver offers, what it writes, and its drawing
/// in both directions and at the largest text size.
@MainActor
struct NotificationsPageTests {
    private let now = SamplePeople.moment

    @Test("The last day's entries show under Today and the rest under Earlier, newest first")
    func sections() {
        let feed = NotificationFeed(.unread, now: now)
        #expect(feed.sections.map(\.id) == ["Today", "Earlier"])
        #expect(feed.sections.map { $0.entries.map(\.id) } == [["n1", "n2", "n3"], ["n4", "n5", "n6", "n7"]])
    }

    @Test("Opening an entry reads it, and Mark All as Read reads every one")
    func reading() {
        var feed = NotificationFeed(.unread, now: now)
        #expect(feed.unreadCount == 3)
        feed.open("n1")
        #expect(feed.unreadCount == 2)
        feed.markAllRead()
        #expect(feed.unreadCount == 0)
        #expect(NotificationFeed(.allRead, now: now).unreadCount == 0)
    }

    @Test("Deleting an entry takes it out; with none left, the page shows its empty state")
    func deleting() {
        var feed = NotificationFeed(.unread, now: now)
        feed.delete("n1")
        #expect(feed.sections.first?.entries.map(\.id) == ["n2", "n3"])
        for id in ["n2", "n3"] {
            feed.delete(id)
        }
        #expect(feed.sections.map(\.id) == ["Earlier"], "a section with no entries goes")
        for id in ["n4", "n5", "n6", "n7"] {
            feed.delete(id)
        }
        #expect(feed.phase == .empty)
        #expect(NotificationFeed(.empty, now: now).phase == .empty)
        var failed = NotificationFeed(.failed, now: now)
        #expect(failed.phase == .failed)
        failed.reload()
        #expect(failed.phase == .loaded)
    }

    @Test("An entry's row offers Delete to VoiceOver, as its swipe does")
    func rowDelete() throws {
        let entry = try #require(NotificationFeed(.unread, now: now).sections.first?.entries.first)
        var deleted = false
        let drawn = DrawnAccessibility(
            NotificationsRow(entry: entry) {} delete: { deleted = true }.frame(width: PageChecks.width)
        )
        try drawn.performAction(named: "Delete")
        #expect(deleted)
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a person's words", arguments: [
        (NotificationsState.unread, "appeared phase=loaded"),
        (.allRead, "appeared phase=loaded"),
        (.empty, "appeared phase=empty"),
        (.offline, "appeared phase=offline"),
        (.failed, "appeared phase=failed"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: NotificationsState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { NotificationsPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: NotificationsState.allCases
    )
    func draws(state: NotificationsState) throws {
        try PageChecks.expectDraws(NotificationsPage(state: state, now: now))
    }

    @Test("At the largest text size the entries still draw inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            NotificationsPage(state: .unread, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: NotificationsPage(state: .unread, now: now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
