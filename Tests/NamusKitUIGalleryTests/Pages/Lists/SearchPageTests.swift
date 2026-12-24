import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Searching the messenger: chats found by their names and messages by their words, newest first; the few each
/// section shows under All and the rest behind See All; the scopes; the recent searches kept as results open, removed
/// and cleared; the phase each state shows; what each state writes (never what was typed, a recent search or a result);
/// and its drawing in both directions and at the largest text size.
@MainActor
struct SearchPageTests {
    private static let now = SampleChats.moment
    private static let locale = Locale(identifier: "en_IN")

    /// What a log must never hold: what was searched for, the recent searches, and the chats' words.
    private static let hidden = PageChecks.chatWords + ["fair", "zebra", "trail map", "itinerary"]

    @Test("A search finds chats by their names and messages by their words, in any case, newest messages first")
    func finds() {
        var search = ChatSearch(.recent, now: Self.now)
        search.query = "FAIR"
        let results = search.results(locale: Self.locale)
        #expect(results.chats.map(\.id) == ["g203"])
        #expect(results.messages.map(\.message.id) == ["s1", "m7", "m6", "m1"])
        search.query = "sunday"
        let sunday = search.results(locale: Self.locale)
        #expect(sunday.chats.isEmpty)
        #expect(sunday.messages.map(\.message.id) == ["g8", "f4", "g5", "g3"])
    }

    @Test("A message found shows in its chat's row in place of the last, without the chat's own marks or draft")
    func messageRow() throws {
        let chat = ListedChat(SampleChats.chat("c101", at: Self.now))
        let found = try #require(chat.thread.messages.first)
        let row = chat.summary(showing: found)
        #expect(row.lastItem?.date == found.date)
        #expect(row.unreadCount == 0)
        #expect(!row.isPinned)
        #expect(row.draft == nil)
        let live = chat.summary()
        #expect(live.lastItem?.date == chat.thread.messages.last?.date)
        #expect(live.unreadCount == chat.unreadCount)
        #expect(live.unreadCount == 3)
        #expect(live.isPinned)
    }

    /// The search handed its conversation over as a copy, and nothing came back: a search after it found nothing
    /// that was sent in it, and the conversation opened again without it.
    @Test("What's sent in a conversation a search opened is found by the next search, and it opens again as left")
    func findsWhatWasSent() throws {
        var search = ChatSearch(.recent, now: Self.now)
        search.query = "Anita"
        let found = try #require(search.results(locale: Self.locale).chats.first)
        let opened = search.open(found.id)
        #expect(opened)
        #expect(search.recents.first == "Anita", "opening a result keeps the search")
        search[conversation: found.id]?.draft = "Marigolds for the table"
        search[conversation: found.id]?.perform(.send, at: Self.now)
        search.query = "marigolds"
        let sent = try #require(search.results(locale: Self.locale).messages.first)
        #expect(sent.chat.id == found.id)
        #expect(sent.message.content == .text("Marigolds for the table"))
        #expect(sent.chat.summary().lastItem?.excerpt == Text(verbatim: "Marigolds for the table"))
        let reopened = search.open(found.id)
        #expect(reopened)
        #expect(search[conversation: found.id]?.messages.last?.content == .text("Marigolds for the table"))
        let openedNobody = search.open("nobody")
        #expect(!openedNobody)
    }

    @Test("Messages sent in two chats are found apart, each with its own chat, though each chat numbers its own")
    func sentInTwoChats() throws {
        var search = ChatSearch(.recent, now: Self.now)
        for id in ["c106", "c108"] {
            let opened = search.open(id)
            #expect(opened)
            search[conversation: id]?.draft = "Marigolds again"
            search[conversation: id]?.perform(.send, at: Self.now)
        }
        search.query = "marigolds"
        let hits = search.results(locale: Self.locale).messages
        #expect(Set(hits.map(\.chat.id)) == ["c106", "c108"])
        #expect(hits.map(\.message.id) == ["sent-1", "sent-1"], "each chat numbers what it sends")
        #expect(Set(hits.map(\.id)).count == hits.count, "so each is known by its chat too")
    }

    @Test("Under All each section shows its first three; See All moves to the section's scope, which shows them all")
    func seeAll() {
        var search = ChatSearch(.results, now: Self.now)
        let results = search.results(locale: Self.locale)
        #expect(search.scope == .all)
        #expect(search.shown(results.messages).map(\.message.id) == ["s1", "m7", "m6"])
        #expect(search.hasMore(results.messages))
        #expect(!search.hasMore(results.chats))
        search.seeAll(.messages)
        #expect(search.scope == .messages)
        #expect(search.shown(results.messages).count == 4)
        #expect(!search.hasMore(results.messages))
        #expect(search.shows(.messages))
        #expect(!search.shows(.chats))
    }

    @Test("Each scope shows its own section, and All shows both")
    func scopes() {
        #expect(ChatSearchScope.allCases.map(\.title) == ["All", "Chats", "Messages"])
        var search = ChatSearch(.results, now: Self.now)
        #expect(search.shows(.chats) && search.shows(.messages))
        search.scope = .chats
        #expect(search.shows(.chats) && !search.shows(.messages))
    }

    @Test("Each state shows its phase: recent searches before typing, then the results, loading or none", arguments: [
        (SearchState.recent, ContentPhase.loaded),
        (.typing, .loading),
        (.results, .loaded),
        (.messages, .loaded),
        (.noResults, .empty)
    ])
    func phases(state: SearchState, phase: ContentPhase) {
        let search = ChatSearch(state, now: Self.now)
        #expect(search.phase(locale: Self.locale) == phase)
    }

    @Test("Typing more after the sample's pause shows what it found")
    func typingFinishes() {
        var search = ChatSearch(.typing, now: Self.now)
        search.query = "fair"
        #expect(search.phase(locale: Self.locale) == .loaded)
    }

    @Test("Opening a result keeps the search first among the recent ones, once, and at most five")
    func remembers() {
        var search = ChatSearch(.recent, now: Self.now)
        #expect(search.recents == ["trail map", "itinerary", "Anita"])
        search.query = "  Itinerary "
        search.remember()
        #expect(search.recents == ["Itinerary", "trail map", "Anita"])
        for query in ["one", "two", "three"] {
            search.query = query
            search.remember()
        }
        #expect(search.recents == ["three", "two", "one", "Itinerary", "trail map"])
        search.query = "   "
        search.remember()
        #expect(search.recents.count == ChatSearch.recentLimit)
    }

    @Test("A recent search runs again when chosen, goes when removed, and all go when cleared")
    func recents() {
        var search = ChatSearch(.recent, now: Self.now)
        search.choose(recentAt: 1)
        #expect(search.query == "itinerary")
        search.removeRecent(at: 0)
        #expect(search.recents == ["itinerary", "Anita"])
        search.clearRecents()
        #expect(search.recents.isEmpty)
    }

    @Test("Each state is drawn at its step, and nothing written carries the search, a recent one or a result",
          arguments: [
              (SearchState.recent, "appeared phase=loaded", "idle"),
              // A search that runs or finds nothing keeps the phase the last results left: loaded at first.
              (.typing, "appeared phase=loaded", "typing"),
              (.results, "appeared phase=loaded", "results"),
              (.messages, "appeared phase=loaded", "results"),
              (.noResults, "appeared phase=loaded", "noResults")
          ])
    func written(state: SearchState, appeared: String, step: String) {
        let entries = PageChecks.entries(of: NavigationStack { SearchPage(state: state, now: Self.now) })
        let written = PageChecks.written(entries, in: SearchTemplateEvents.category)
        #expect(written.contains(Written(.debug, "searchPhase phase=\(step)")))
        #expect(written.first { $0.level == .notice } == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: SearchState.allCases)
    func draws(state: SearchState) throws {
        try PhoneScreen.expectDraws(SearchPage(state: state, now: Self.now))
    }

    @Test("At the largest text size the results and the recent searches still draw inside a phone's screen",
          arguments: [SearchState.results, .recent])
    func largestText(state: SearchState) throws {
        try PhoneScreen.expectDraws(
            SearchPage(state: state, now: Self.now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: SearchPage(state: .results, now: Self.now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
