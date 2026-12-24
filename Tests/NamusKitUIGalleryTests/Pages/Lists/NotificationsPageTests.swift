import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// What happened, newest first: the last day's entries apart from the rest, read and unread, one about several
/// people, opening, deleting and marking all read, the Delete action VoiceOver offers, what it writes, and its drawing
/// in both directions and at the largest text size.
@MainActor
struct NotificationsPageTests {
    private let now = SamplePeople.moment

    /// A calendar counting days in `zone`, as the page counts them in the reader's time zone.
    private static func calendar(in zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    @Test("Today's entries show under Today, as the reader's calendar counts days, and the rest under Earlier")
    func sections() throws {
        // The sample's moment is twenty past six in the morning in Kolkata: Imran's and Tanvi's likes came twenty hours
        // before, yesterday morning, so they're Earlier, however recent.
        let feed = NotificationFeed(.unread, now: now)
        let kolkata = feed.sections(in: try Self.calendar(in: "Asia/Kolkata"))
        #expect(kolkata.map(\.id) == ["Today", "Earlier"])
        #expect(kolkata.map { $0.entries.map(\.id) } == [["n1", "n2"], ["n3", "n4", "n5", "n6", "n7"]])
        // Fifty minutes after midnight in London, nothing came today.
        let london = feed.sections(in: try Self.calendar(in: "Europe/London"))
        #expect(london.map { $0.entries.map(\.id) } == [["n1", "n2", "n3", "n4", "n5", "n6", "n7"]])
        #expect(london.map(\.id) == ["Earlier"])
    }

    @Test("Mark All as Read works only once the entries show, while one is unread", arguments: [
        (NotificationsState.unread, true),
        (.allRead, false),
        (.empty, false),
        (.offline, true),
        (.failed, false),
        (.loading, false)
    ])
    func markAllReadWhileShown(state: NotificationsState, canMark: Bool) {
        var feed = NotificationFeed(state, now: now)
        #expect(feed.canMarkAllRead == canMark)
        let unread = feed.unreadCount
        feed.markAllRead()
        #expect(feed.unreadCount == (canMark ? 0 : unread), "it reads nothing it doesn't show")
    }

    @Test("Pulling the list loads the notifications again")
    func pullToRefresh() {
        #expect(PageChecks.pullsToRefresh(NotificationsPage(state: .unread, now: now).body))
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
    func deleting() throws {
        var feed = NotificationFeed(.unread, now: now)
        let kolkata = try Self.calendar(in: "Asia/Kolkata")
        feed.delete("n1")
        #expect(feed.sections(in: kolkata).first?.entries.map(\.id) == ["n2"])
        feed.delete("n2")
        #expect(feed.sections(in: kolkata).map(\.id) == ["Earlier"], "a section with no entries goes")
        for id in ["n3", "n4", "n5", "n6", "n7"] {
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
        let entry = try #require(NotificationFeed(.unread, now: now).entries.first)
        var deleted = false
        let drawn = DrawnAccessibility(
            NotificationsRow(entry: entry) {} delete: { deleted = true }.frame(width: PhoneScreen.width)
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
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: NotificationsState.allCases
    )
    func draws(state: NotificationsState) throws {
        try PhoneScreen.expectDraws(NotificationsPage(state: state, now: now))
    }

    @Test("At the largest text size the entries still draw inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            NotificationsPage(state: .unread, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: NotificationsPage(state: .unread, now: now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
