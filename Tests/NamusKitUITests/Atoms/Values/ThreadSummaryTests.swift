import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct ThreadSummaryTests {
    @Test("A conversation reads as unread with something unread, or when the person marked it so", arguments: [
        (0, false, false),
        (3, false, true),
        (0, true, true),
        (-2, false, false),
        (-2, true, true)
    ])
    func unread(count: Int, isMarkedUnread: Bool, isUnread: Bool) {
        let thread = ThreadSummary(id: "thread", title: "A", unreadCount: count, isMarkedUnread: isMarkedUnread)
        #expect(thread.isUnread == isUnread)
        #expect(thread.shownUnreadCount == max(count, 0))
    }

    @Test("A group's picture shows no presence, a member composing included: it's never online itself", arguments: [
        Presence.composing(.text),
        Presence.composing(.audio),
        Presence.online,
        Presence.recentlyActive,
        Presence.lastSeen(Date(timeIntervalSince1970: 1_000))
    ])
    func groupPresence(given: Presence) {
        let group = ThreadSummary(id: "group", title: "Family", isGroup: true, presence: given)
        #expect(group.avatarPresence == .hidden)
    }

    @Test("A conversation with one person shows their presence on the picture as it is")
    func personPresence() {
        let lastSeen = Presence.lastSeen(Date(timeIntervalSince1970: 1_000))
        #expect(ThreadSummary(id: "thread", title: "A", presence: lastSeen).avatarPresence == lastSeen)
        #expect(ThreadSummary(id: "thread", title: "A", presence: .online).avatarPresence == .online)
        let typing = ThreadSummary(id: "thread", title: "A", presence: .composing(.text))
        #expect(typing.avatarPresence == .composing(.text))
    }

    @Test("The avatar's colour comes from the identifier unless the app gives a seed")
    func colorSeed() {
        #expect(ThreadSummary(id: "thread", title: "A").colorSeed == "thread")
        #expect(ThreadSummary(id: "thread", title: "A", colorSeed: "person").colorSeed == "person")
    }

    @Test("A new conversation's summary is quiet: nothing unread, muted, pinned or shown about presence")
    func defaults() {
        let thread = ThreadSummary(id: "thread", title: "A")
        #expect(thread.lastItem == nil)
        #expect(thread.draft == nil)
        #expect(!thread.isUnread)
        #expect(!thread.mentionsYou && !thread.isMuted && !thread.isPinned && !thread.isGroup)
        #expect(thread.presence == .hidden)
        #expect(thread.verifications.isEmpty, "the kit claims no check itself")
        #expect(thread.highlight == nil)
        #expect(thread.subject == nil, "a conversation is with someone, and about nothing, unless the app says")
    }

    @Test("A subject keeps its title, photo and price: one price, a range or a period; without them it has none")
    func subject() throws {
        let photo = ImageReference(id: "bike")
        let rent = Pricing(amount: 15_000, currencyCode: "INR", period: .month)
        let subject = ThreadSummary.Subject(Text(verbatim: "Road bike, 21 gears"), image: photo, price: rent)
        #expect(subject.title == Text(verbatim: "Road bike, 21 gears"))
        #expect(subject.image == photo)
        #expect(subject.price == rent)
        #expect(subject.price?.period == .month && subject.price?.single == nil, "a price per period isn't one price")
        let bare = ThreadSummary.Subject(Text(verbatim: "Road bike"))
        #expect(bare.image == nil && bare.price == nil)
        let bike = Price(amount: 12_500, currencyCode: "INR")
        let once = ThreadSummary.Subject(Text(verbatim: "Road bike"), price: Pricing(bike))
        #expect(once.price?.single == bike, "one price, paid once")
        let range = try #require(Pricing(
            price: Price(amount: 800, currencyCode: "INR"),
            highestPrice: Price(amount: 500, currencyCode: "INR")
        ))
        let ranged = ThreadSummary.Subject(Text(verbatim: "Repair"), price: range)
        #expect(ranged.price?.price == Price(amount: 500, currencyCode: "INR"), "a range keeps its lowest first")
        #expect(ranged.price?.highestPrice == Price(amount: 800, currencyCode: "INR"))
        let about = ThreadSummary(id: "thread", title: "A", subject: subject)
        #expect(about.subject == subject)
        #expect(about != ThreadSummary(id: "thread", title: "A", subject: bare))
        #expect(about != ThreadSummary(id: "thread", title: "A"))
    }

    @Test("What was checked about the other person and their status are the app's, kept as given")
    func marks() {
        let topRated = Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill")
        let thread = ThreadSummary(id: "thread", title: "A", verifications: [.phone, .phone], highlight: topRated)
        #expect(thread.verifications == [.phone, .phone], "the row shows each once; the value keeps what it's given")
        #expect(thread.highlight == topRated)
        #expect(thread != ThreadSummary(id: "thread", title: "A", verifications: [.phone, .phone]))
    }

    @Test("A last item is words, with no author or status, unless the app says otherwise")
    func lastItemDefaults() {
        let item = ThreadSummary.LastItem(date: Date(timeIntervalSince1970: 1_000))
        #expect(item.kind == .text)
        #expect(item.excerpt == nil && item.author == nil && item.status == nil)
    }
}
