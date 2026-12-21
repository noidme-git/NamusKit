import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The person's matches: new ones in a strip, the soonest to expire first, each ring filling with the share of its day
/// left and warning in the last three hours, and gone once its day runs out unanswered; conversations, the newest
/// first; opening a match; the grid of new matches; what each state writes (never a name or what anyone wrote); and
/// its drawing in both directions and at the largest text size.
@MainActor
struct MatchListPageTests {
    /// The moment the matches are looked at.
    private static let moment = SamplePeople.moment

    /// What a log must never hold: the people's names and details, and what the matches wrote.
    private static var hidden: [String] {
        SamplePeople.matches(at: moment).flatMap(\.messages).compactMap(\.content.excerpt) + PageChecks.peopleWords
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

    @Test("A new match leaves the strip the moment its day runs out")
    func expires() {
        var list = MatchList(.newMatches, now: Self.moment)
        list.now = Self.moment.addingTimeInterval(8 * 60 * 60 - 1)
        #expect(list.newMatches.map(\.id) == ["u110", "u107", "u103"])
        list.now = Self.moment.addingTimeInterval(8 * 60 * 60)
        #expect(list.newMatches.map(\.id) == ["u107", "u103"])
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

    @Test("Opening a new match opens its empty conversation, and the match no longer reads as new")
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
        let talking = list.open("u102")
        #expect(talking?.messages.count == 3)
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
        let entries = PageChecks.entries(of: NavigationStack { MatchListPage(state: state, now: Self.moment) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: MatchListState.allCases)
    func draws(state: MatchListState) throws {
        try PageChecks.expectDraws(NavigationStack { MatchListPage(state: state, now: Self.moment) })
    }

    @Test(
        "At the largest text size the page still draws inside a phone's screen, in both directions",
        arguments: [MatchListState.expiring, .empty]
    )
    func largestText(state: MatchListState) throws {
        try PageChecks.expectDraws(
            NavigationStack { MatchListPage(state: state, now: Self.moment) }
                .environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("Every new match shows as a profile tile in a grid of its own, which writes no name")
    func grid() throws {
        let grid = NavigationStack { NewMatchesGrid(list: .constant(MatchList(.expiring, now: Self.moment))) }
        try PageChecks.expectDraws(grid)
        let entries = PageChecks.entries(of: grid)
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: MatchListPage(state: .newMatches, now: Self.moment)
                .frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
