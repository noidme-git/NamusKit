import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// What every conversation page shares through its thread and its screen: an item made elsewhere, such as a place,
/// sent as the person's newest, but never an offer, which only the offer actions send; a comment on something from outside the conversation; the notes a page gives its
/// conversation, shown even before anything is written; who's named in a conversation with someone outside the
/// contacts; and the page's own first row.
@MainActor
struct ChatScreenTests {
    private let now = SampleChats.moment

    /// How many notices with a symbol `page` draws, as VoiceOver reads each: its symbol, which is decoration, then its
    /// words as one element, in the notice's group.
    private static func notices(in page: some View) -> Int {
        let notice = [
            ViewAccessibility.hidden, InlineNoticeLook.wordsAccessibility(isDay: false), InlineNoticeLook.accessibility
        ]
        let applied = AppliedAccessibilityReading.values(
            in: NavigationStack { page }.frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        return applied.indices.dropLast(notice.count - 1).filter { start in
            Array(applied[start..<start + notice.count]) == notice
        }.count
    }

    /// Someone outside the person's contacts, such as a seller or a match, with one question from the person.
    private var outsider: SampleChat {
        let seller = SampleContact(id: "s900", name: "Tara", about: "Sells what she made")
        return SampleChat(
            party: .person(seller),
            messages: [SampleMessage(id: "q1", author: nil, date: now, content: .text("Is it still there?"))],
            typing: "s900"
        )
    }

    @Test("An item made elsewhere, such as a place, goes in as the person's newest, still sending, past the draft")
    func sendItem() throws {
        var thread = ChatThread(outsider)
        thread.draft = "And the colour?"
        let place = SampleMessageContent.place(name: SamplePlaces.here.name, address: SamplePlaces.here.address)
        thread.perform(.sendItem(place), at: now.addingTimeInterval(60))
        let sent = try #require(thread.messages.last)
        #expect(sent.content == place)
        #expect(sent.isMine)
        #expect(sent.status == .pending)
        #expect(sent.replyTo == nil)
        #expect(thread.draft == "And the colour?", "what the person was writing stays theirs")
    }

    @Test("An offer made elsewhere sends nothing: only making, answering and countering one sends an offer's step")
    func sendItemSendsNoOffer() {
        var thread = ChatThread(outsider)
        let before = thread.messages
        let offer = SampleMessageContent.offer(SampleOfferStep(offer: "o1", .make, amount: 1_500))
        thread.perform(.sendItem(offer), at: now.addingTimeInterval(60))
        thread.send([offer], at: now.addingTimeInterval(60))
        #expect(thread.messages == before)
        thread.perform(.makeOffer(1_500), at: now.addingTimeInterval(60))
        #expect(thread.messages.count == before.count + 1, "the offer actions still send one")
    }

    @Test("A reply to something from outside the conversation quotes it as given and comments on it")
    func outsideItem() throws {
        var thread = ChatThread(outsider)
        let prompt = QuoteSummary(
            author: Text(verbatim: "Tara"),
            colorSeed: "s900",
            content: .available(kind: .voice(.seconds(12)), excerpt: Text(verbatim: "My idea of a lazy Sunday"))
        )
        thread.outsideItems["prompt"] = prompt
        thread.perform(.reply("prompt"), at: now)
        #expect(thread.composing == .replying("prompt"))
        #expect(thread.quote(of: "prompt") == prompt)
        #expect(thread.quoteKind(of: "prompt") == .comment)
        #expect(thread.quoteKind(of: "q1") == .reply, "an item of the conversation is answered")
        thread.draft = "Mine too"
        thread.perform(.send, at: now.addingTimeInterval(60))
        #expect(try #require(thread.messages.last).replyTo == "prompt")
    }

    @Test("A conversation opens with its party's notes, and a page's own notes take their place")
    func notes() {
        var thread = ChatThread(outsider)
        #expect(thread.notes == [
            ChatNote(words: "Messages and calls in this chat are end-to-end encrypted", systemImage: "lock.fill")
        ])
        thread.notes = [ChatNote(words: "Meet in a public place", systemImage: "shield")]
        let notices = thread.rows(in: .current).compactMap { row -> String? in
            guard case .notice(let words, _) = row.kind else { return nil }
            return words
        }
        #expect(notices == ["Meet in a public place"])
    }

    @Test("Before anything is written, a conversation still opens with its notes, over what the page shows instead")
    func notesBeforeAnything() {
        let seller = SellerChat(.firstQuestion, now: now)
        #expect(seller.thread.phase == .empty)
        #expect(seller.thread.notes.map(\.systemImage) == ["checkmark.shield"], "the note on paying safely")
        #expect(Self.notices(in: SellerChatPage(state: .firstQuestion, now: now)) == 1)
        let empty = ChatThread(.empty, now: now)
        #expect(empty.phase == .empty)
        #expect(Self.notices(in: ConversationPage(state: .empty, now: now)) == empty.notes.count)
    }

    @Test("Who the conversation is with is named from it, even when they aren't in the person's contacts")
    func outsiderNamed() {
        let thread = ChatThread(outsider)
        #expect(thread.typistName == "Tara")
        #expect(thread.contact("s900").name == "Tara")
        #expect(thread.contact("c102").name == "Farhan", "anyone else is one of the person's contacts")
    }

    @Test("A page's own first row comes before the timeline, and shows even before anything is written")
    func introRow() {
        let rows = [ChatRow(id: "day-1", kind: .day(now)), ChatRow(id: "q1", kind: .notice("Hi", systemImage: "hand"))]
        #expect(ChatScreenLook.items(rows, intro: "intro") == ["intro", "day-1", "q1"])
        #expect(ChatScreenLook.items(rows, intro: nil) == ["day-1", "q1"])
        #expect(ChatScreenLook.phase(.empty, hasIntro: true) == .loaded)
        #expect(ChatScreenLook.phase(.empty, hasIntro: false) == .empty)
        #expect(ChatScreenLook.phase(.failed, hasIntro: true) == .failed)
    }

    @Test("What the send screen and the place picker hand back comes in as the person's newest items, in order")
    func attached() {
        var thread = ChatThread(.oneToOne, now: now)
        var send = MediaSend(picked: thread.nextPick, to: thread.party)
        send.caption = "From today"
        thread.sendPicked(send.contents, at: now)
        thread.send([PlacePicker(.placeChosen).content(at: now)], at: now)
        let newest = Array(thread.messages.suffix(3))
        #expect(newest.map(\.content) == [
            .album(["pick-1", "pick-2"]),
            .text("From today"),
            .place(name: "Chai corner", address: "Lane 3, by the fair")
        ])
        #expect(newest.allSatisfy { $0.isMine && $0.status == .pending })
    }

    /// A quote of an offer said "Offer" in the gallery's own words, beside no amount, where any chat reads the text
    /// the step was sent with.
    @Test("A step of an offer reads in a quote of it as the kit's text it's sent with, amount and all")
    func offerQuote() {
        let made = SampleMessageContent.offer(SampleOfferStep(offer: "o1", .make, amount: 1_500))
        #expect(made.kind == .text)
        #expect(made.excerpt == "Offered ₹1,500")
        #expect(SampleMessageContent.offer(SampleOfferStep(offer: "o1", .counter, amount: 1_400)).excerpt
            == "Countered with ₹1,400")
        #expect(SampleMessageContent.offer(SampleOfferStep(offer: "o1", .decline)).excerpt == "Declined the offer")
    }
}
