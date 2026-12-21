import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The person's matches: new ones in a strip, the soonest to expire first, each ring filling with the share of its day
/// left and warning in the last three hours, and gone, unopenable, once its day runs out unanswered, the page drawing
/// the list again at that moment; conversations, the newest first, read once opened; each card's reading; the grid of
/// new matches; what each state writes (never a name or what anyone wrote); and its drawing in both directions and at
/// the largest text size.
@MainActor
struct MatchListPageTests {
    /// The moment the matches are looked at.
    private static let moment = SamplePeople.moment
    /// An hour, in seconds.
    private static let hour: TimeInterval = 60 * 60

    /// What a log must never hold: the people's names and details, and what the matches wrote.
    private static var hidden: [String] {
        SamplePeople.matches(at: moment).flatMap(\.messages).compactMap(\.content.excerpt) + PageChecks.peopleWords
    }

    /// The page in `state` as the gallery opens it: its matches made now, which its timeline draws at the real moment,
    /// so its strip shows.
    private static func page(_ state: MatchListState) -> some View {
        NavigationStack { MatchListPage(state: state) }
    }

    @Test("New matches wait in a strip, the soonest to expire first; one nobody wrote to within its day never shows")
    func strip() {
        let list = MatchList(.newMatches, now: Self.moment)
        #expect(list.newMatches.map(\.id) == ["u110", "u107", "u103"])
        #expect(list.phase == .loaded)
    }

    @Test("Each ring fills with the share of its day left, and warns in the last three hours")
    func timeLeft() {
        let list = MatchList(.expiring, now: Self.moment)
        #expect(list.newMatches.map(\.id) == ["u104", "u110", "u107", "u103"])
        #expect(list.newMatches.map { Int($0.timeLeftShare(at: list.now) * 100) } == [6, 33, 62, 91])
        #expect(list.newMatches.map { $0.isExpiring(at: list.now) } == [true, false, false, false])
    }

    /// The page looked at its list only as it opened: a match whose day ran out while it showed kept its card, and a
    /// tap opened a chat with it.
    @Test("Looked at past a new match's day, the strip leaves it out and it no longer opens; the others still do")
    func expires() {
        let list = MatchList(.newMatches, now: Self.moment)
        // u110 matched 16 hours before the moment, so its day ends 8 hours after it.
        let ends = Self.moment.addingTimeInterval(8 * Self.hour)
        #expect(list.at(ends.addingTimeInterval(-1)).newMatches.map(\.id) == ["u110", "u107", "u103"])
        var later = list.at(ends)
        #expect(later.now == ends)
        #expect(later.newMatches.map(\.id) == ["u107", "u103"])
        #expect(later.open("u110") == nil)
        #expect(later.open("u107")?.id == "u107")
        #expect(later.open("u102")?.id == "u102", "a conversation never expires")
    }

    @Test("Once the last new match expires the strip is gone and the conversations still show; the next one leads")
    func lastExpires() {
        let list = MatchList(.newMatches, now: Self.moment).at(Self.moment.addingTimeInterval(22 * Self.hour))
        #expect(list.newMatches.isEmpty)
        #expect(list.phase == .loaded)
        #expect(list.conversations.count == 4)
        let expiring = MatchList(.expiring, now: Self.moment)
        #expect(expiring.at(Self.moment.addingTimeInterval(1.5 * Self.hour)).newMatches.first?.id == "u110")
    }

    @Test("The list is drawn again as it shows, then the moment each new match expires, and at nothing past")
    func schedule() {
        let list = MatchList(.expiring, now: Self.moment)
        let expiries = [1.5, 8, 15, 22].map { Self.moment.addingTimeInterval($0 * Self.hour) }
        #expect(list.schedule.entries(from: Self.moment, mode: .normal) == [Self.moment] + expiries)
        let later = Self.moment.addingTimeInterval(8 * Self.hour)
        #expect(list.schedule.entries(from: later, mode: .normal) == [later] + expiries.suffix(2))
        let talking = MatchList(.conversations, now: Self.moment)
        #expect(talking.schedule.entries(from: Self.moment, mode: .normal) == [Self.moment], "a conversation stays")
    }

    @Test("The page draws its list on that schedule, so a new match leaves the strip and the grid as its day ends")
    func drawnOnTheSchedule() {
        let list = MatchList(.expiring, now: Self.moment)
        let page = MatchListPage(state: .expiring, now: Self.moment)
        #expect(PageChecks.stored(MatchExpirySchedule.self, in: page.body) == [list.schedule])
        let grid = NewMatchesGrid(list: .constant(list))
        #expect(PageChecks.stored(MatchExpirySchedule.self, in: grid.body) == [list.schedule])
    }

    @Test("Conversations show the newest first, with how many are unread")
    func conversations() {
        let list = MatchList(.newMatches, now: Self.moment)
        #expect(list.conversations.map(\.id) == ["u102", "u105", "u109", "u106"])
        #expect(list.conversations.map(\.unreadCount) == [2, 0, 0, 0])
    }

    @Test("With no new matches only the conversations show; with no matches at all the list is empty")
    func noNewMatches() {
        let talking = MatchList(.conversations, now: Self.moment)
        #expect(talking.newMatches.isEmpty)
        #expect(talking.conversations.map(\.id) == ["u102", "u105", "u109", "u106"])
        #expect(talking.phase == .loaded)
        let none = MatchList(.empty, now: Self.moment)
        #expect(none.newMatches.isEmpty)
        #expect(none.conversations.isEmpty)
        #expect(none.phase == .empty)
    }

    /// Opening a match's conversation left it unread, where the inbox reads a chat as it opens it.
    @Test("Opening a new match opens its empty conversation, and the match no longer reads as new; a chat opens read")
    func open() throws {
        var list = MatchList(.newMatches, now: Self.moment)
        let match = try #require(list.newMatches.last)
        #expect(list.isNew(match))
        let opened = list.open(match.id)
        let chat = try #require(opened)
        #expect(chat.id == "u103")
        #expect(chat.messages.isEmpty)
        #expect(!list.isNew(match))
        #expect(list.newMatches.map(\.id) == ["u110", "u107", "u103"], "opening isn't writing: it stays in the strip")
        let opening = list.open("u102")
        let talking = try #require(opening)
        #expect(talking.messages.count == 3)
        #expect(talking.firstUnread == "k2", "it opens where the person stopped reading")
        #expect(list.conversations.first { $0.id == "u102" }?.unreadCount == 0, "and is read once opened")
        let nobody = list.open("nobody")
        #expect(nobody == nil)
    }

    @Test("A failed load can be tried again")
    func reload() {
        var list = MatchList(.failed, now: Self.moment)
        #expect(list.phase == .failed)
        list.reload()
        #expect(list.phase == .loaded)
        #expect(MatchList(.loading, now: Self.moment).phase == .loading)
    }

    /// Nothing checked what a card reads: the ring is hidden from VoiceOver, so the countdown is the only way the
    /// time left and its warning reach it.
    @Test("Each new match's card is one button that reads the name and the time left, the match in its last hours too")
    func cards() {
        func isTimeLeft(_ value: ViewAccessibility) -> Bool {
            AccessibilityWords(value).label == "Time left"
        }
        let list = MatchList(.expiring, now: Self.moment)
        #expect(list.newMatches.first?.id == "u104")
        let strip = NewMatchesStrip(list: list) { _ in } seeAll: {}
        let applied = AppliedAccessibilityReading.values(in: strip.frame(width: PageChecks.width))
        // Inner views first: each card's countdown, then the card's button around it.
        let countdownsInButtons = zip(applied, applied.dropFirst()).count { countdown, button in
            isTimeLeft(countdown) && button == ButtonChromeLook.labelAccessibility
        }
        #expect(countdownsInButtons == list.newMatches.count)
        for match in list.newMatches {
            let words = WebsiteGallery.shownWords(in: NewMatchCard(match: match) {}.body)
            #expect(words.contains(match.person.name), "\(match.id)")
        }
    }

    @Test(
        "Each state is drawn under its template's phase, and nothing written carries a name or what anyone wrote",
        arguments: [
            (MatchListState.newMatches, "appeared phase=loaded"),
            (.expiring, "appeared phase=loaded"),
            (.conversations, "appeared phase=loaded"),
            (.empty, "appeared phase=empty"),
            (.loading, "appeared phase=loading"),
            (.failed, "appeared phase=failed")
        ]
    )
    func written(state: MatchListState, appeared: String) {
        let entries = PageChecks.entries(of: Self.page(state))
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: MatchListState.allCases)
    func draws(state: MatchListState) throws {
        try PageChecks.expectDraws(Self.page(state))
    }

    @Test(
        "At the largest text size the page still draws inside a phone's screen, in both directions",
        arguments: [MatchListState.expiring, .empty]
    )
    func largestText(state: MatchListState) throws {
        try PageChecks.expectDraws(Self.page(state).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("Every new match shows as a profile tile in a grid of its own, which writes no name")
    func grid() throws {
        let grid = NavigationStack { NewMatchesGrid(list: .constant(MatchList(.expiring, now: .now))) }
        try PageChecks.expectDraws(grid)
        let entries = PageChecks.entries(of: grid)
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: MatchListPage(state: .newMatches).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
