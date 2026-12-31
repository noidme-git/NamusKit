# Chats about listings

Build the chat between someone and a listing's owner: one thread for each listing, the listing pinned over the
timeline with where it stands, the owner's Mark as Sold or the other person's Report in its menu, and offers made and
answered under the listing's rules.

## Overview

NamusKitChatUI's article "A conversation about a thing" composes the screen from kit parts for anything a
conversation can be about. This one fills it in for a listing: each part below maps NamusKitListings onto what that
screen takes, and the listing's rules stay with the ``NamusKitListings/ListingCenter``, the authority on the listing
and its offers. The words a person reads beyond the kits', such as quick replies and safety tips, are the app's.

| Need | Parts |
|---|---|
| One thread for each person and listing | ``NamusKitChatUI/ConversationRecord/Subject/init(_:form:)``, ``NamusKitListings/Listing/ID/init(_:form:)``, in the app's ``ListingSubjectForm`` |
| The listing over the timeline | ``NamusKitUI/ProductSummary/init(conversationAbout:at:words:lifecycle:subtitle:notes:highlights:)``, in NamusKitUI's `ProductCard` in its list style |
| Mark as Sold | ``ListingConversationActions``' menu items, in the card's menu |
| Report the listing | the app's Report in the card's menu, opening NamusKitUI's `reportSheet(item:)` for the listing's ``NamusKitListings/Listing/reportSubject``, filed through NamusKitModerationUI's `ReportFiling` |
| Offers under the listing's rules | ``ListingOfferPolicy/answers(to:by:)`` as the conversation model's offer policy, and ``ListingOfferPolicy/receive(_:)`` for each message the conversation service brings |
| A step taken outside the chat | ``NamusKitChatUI/MessageRecord/Offer/init(_:on:answering:expirationDate:)`` and ``NamusKitListings/ListingOffer/Step/init(_:on:answering:)`` |
| Quick replies and safety tips | NamusKitUI's `SuggestionChips` and `Banner`, in the app's own words |

## One thread for each listing

A conversation about a listing names it by its ``NamusKitChatUI/ConversationRecord/Subject``, so the app's
conversation service keeps one thread for each person and listing. The subject is the listing's identifier in a form
the app chooses once, the same on every phone: ``ListingSubjectForm/identifier``, the default, is the identifier as it
is, which on a backend over Nostr relays is the listing's event address; ``ListingSubjectForm/prefixed(_:)`` marks the
listings' subjects, for an app whose conversations are about orders or events too.

```swift
let form = ListingSubjectForm.prefixed("listing:")
let subject = ConversationRecord.Subject(listing.id, form: form)   // nil only past a subject's 128 bytes
let listingID = chat.subject.flatMap { Listing.ID($0, form: form) }
```

A chat row about the listing takes ``NamusKitUI/ThreadSummary/Subject`` from the ``NamusKitListings/Listing/Reference``
the conversation carries.

## The screen

The listing goes in `ConversationTemplate`'s `banners`, as the card NamusKitChatUI's article pins there: its tap opens
the listing, its menu holds the owner's moves, and its first highlight says where the listing stands once it's no
longer live, in ``ListingWords``' words: "Sold" once its deal went through, and the app's word for a paused listing,
such as "Reserved".

```swift
import NamusKitChatUI
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI

struct ListingChat: View {
    var model: ConversationModel
    var listing: Listing
    var actions: ListingConversationActions
    var words: ListingWords
    var quickReplies: [String]          // The app's own words, such as a question a buyer often asks.
    var now: Date
    var open: () -> Void                // Opens the listing's own screen.

    var body: some View {
        ConversationTemplate(items: model.timeline.map(\.id)) { id, _ in
            if let item = model.timeline.first(where: { $0.id == id }) {
                TimelineRow(item: item, model: model)  // The app's row, as NamusKitChatUI's article shows it.
            }
        } banners: {
            ProductCard(ProductSummary(conversationAbout: listing, at: now, words: words),
                        menuItems: actions.menuItems, onOpen: open) { EmptyView() }
                .productCardStyle(.list)
            Banner("Meet in a public place", systemImage: "shield")  // The app's safety tip, in its own words.
        } composer: {
            Composer("Message", text: Bindable(model).draft) {
                SuggestionChips(quickReplies) { index in model.draft = quickReplies[index] }
            } recording: {
                EmptyView()
            } send: {
                SendButton(mode: .send) { Task { await model.send() } }
                    .disabled(!model.canSend)
            }
        }
        .toast(item: Bindable(actions).failure) { _ in Toast("Couldn't mark as sold") }  // The app's words.
        .task { await model.start() }
        .onDisappear { model.stop() }
    }
}
```

## Mark as Sold

``ListingConversationActions`` gives the card's menu the owner's moves the centre allows now: Mark as Sold by
default, and those an app adds, such as pausing, in its order; someone else's listing gets none. Mark as Sold closes
the listing through the centre as a deal done with the person in the conversation, dated now:

```swift
let actions = ListingConversationActions(center: listings, listingID: listing.id, counterparty: chat.person, log: log)
```

The centre queues the close, so it's sent once the backend can be reached, after a relaunch too, and the menu stops
offering it once it's on its way. The card reads Sold once the backend applies it. A move the backend refuses leaves
``ListingConversationActions/failure`` once, with the move and why, and the move is offered again; the app says so in
its own words.

## Report the listing

The person talking to the owner reports the listing from the same card's menu, as an item: the listing's
``NamusKitListings/Listing/reportSubject``, owned by its owner. Reporting the person goes through the conversation's
safety menu instead, as NamusKitModerationUI's landing page shows under Getting started. The owner's own listing has no
Report, and someone else's has no owner's moves, so the menu holds one or the other:

```swift
@State private var reporting: Listing?

let report = MenuAction(id: "listing-report", "Report", systemImage: "flag") { reporting = listing }
ProductCard(ProductSummary(conversationAbout: listing, at: now, words: words),
            menuItems: listing.owner == me ? actions.menuItems : [report], onOpen: open) { EmptyView() }
    .productCardStyle(.list)
    .reportSheet(
        item: $reporting,
        title: Text("Report listing"),
        question: Text("Why are you reporting this listing?"),
        reasons: filing.reasons(catalogue, for: .item)
    ) { listing, reasonID, details in
        try await filing.file(listing.reportSubject, reasonID: reasonID, details: details)
    }
```

`me` is the person on the phone, by the ``NamusKitCore/PersonID`` the listings backend names a listing's owner by, and
`filing` and `catalogue` are made as the landing page's "Reporting a listing" says: the report goes to the app's
NamusKitModeration `ReportDesk`, with the reasons its catalogue lists for items, and the centre and the listing
service send none. The words, the menu item's among them, are the app's.

## Offers under the listing's rules

The conversation carries an offer's steps between the phones, and the centre owns the offer and its rules: it works
out each step through the ``NamusKitListings/ListingOffer/Negotiation`` of its
``NamusKitListings/ListingCenter/policy``, so both phones that see the same steps hold the same offer.
``ListingOfferPolicy`` joins the two, reading the rules from the centre. Give the conversation model its answers as
the offer policy, so an offer's card offers only what the listing's rules allow on the centre's offer: no counter at
the last round, no answer past the answer window, and none on an offer the rules refused, such as one on a price that
takes no offers.

```swift
let offers = ListingOfferPolicy(center: listings, listingID: listing.id, subjectForm: form, log: log)
let model = ConversationModel(conversationID: chat.id, service: ListingOfferFeed(base: conversations, offers: offers),
                              people: people, offerPolicy: offers.answers, log: log)
```

The model shows the messages of each page it loads and of each change ``NamusKitChatUI/ConversationService`` reports
in its updates, the person's own sent messages among them. Take each of them to ``ListingOfferPolicy/receive(_:)``
before the model gets it, so the card is laid out on the offer the step made: wrap the app's conversation service in
one that does so for both, and passes everything else through.

```swift
// The app's own wrapper, around the conversation service it already has.
struct ListingOfferFeed: ConversationService {
    let base: any ConversationService
    let offers: ListingOfferPolicy

    func loadMessages(in conversationID: ConversationRecord.ID, before message: MessageRecord.Key?, limit: Int)
        async throws -> [MessageRecord] {
        let page = try await base.loadMessages(in: conversationID, before: message, limit: limit)
        await take(page)
        return page
    }

    func updates(in conversationID: ConversationRecord.ID) async -> AsyncStream<ConversationRecord.Change> {
        let changes = await base.updates(in: conversationID)
        let (stream, continuation) = AsyncStream.makeStream(of: ConversationRecord.Change.self)
        let feed = Task {
            for await change in changes {
                if case .messagesSaved(let messages) = change {
                    await take(messages)
                }
                continuation.yield(change)
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in feed.cancel() }
        return stream
    }

    // The other requirements pass through to `base` as they are.

    private func take(_ messages: [MessageRecord]) async {
        for message in messages {
            // A step the rules refuse leaves the offer as it was, and its card offers no answers.
            _ = try? await offers.receive(message)
        }
    }
}
```

A step goes with the date its author sent it, as the conversation's signed message gives it, and one dated further
ahead than the rules' clock tolerance is refused. The person's own step goes once it's sent, as the other side gets it
only then. It's worked out on the listing the centre holds, so a step that arrives while the backend can't be reached
still reaches the centre. Where the conversation and the centre disagree, such as a counter the rules refused, the
card offers no answers, and the centre's offer is the one that counts.

The conversation must name each person by the same ``NamusKitCore/PersonID`` the listings backend uses for a
listing's owner and an offer's buyer: ``ListingOfferPolicy`` takes a message's author as the person who took its step,
and ``ListingConversationActions`` records its counterparty as the person a listing marked as sold went to. A
conversation that names people by another key has the owner's own steps refused, and closes the listing with the
wrong person.

Show the app's button for making an offer only where the centre's rules allow one, with
``NamusKitListings/ListingOffer/Negotiation/canMakeOffer(on:by:openOffers:at:)``, and give a make and a counter the
expiry the rules' answer window sets, so the card lapses when the offer does:

```swift
let lapse = listings.policy.negotiation.answerWindow.map { now.addingTimeInterval($0 / .seconds(1)) }
await model.makeOffer(amount: amount, currencyCode: listing.content.pricing?.currencyCode ?? "", expirationDate: lapse)
```

## A step taken outside the chat

A step can start elsewhere, such as an offer made from the listing's page or answered from the app's list of offers.
``NamusKitChatUI/MessageRecord/Offer/init(_:on:answering:expirationDate:)`` gives the record the conversation carries
for it, in the listing's currency, an accept naming the offer's latest amount; send it with the step's sentence as its
words, through the app's conversation service. ``NamusKitListings/ListingOffer/Step/init(_:on:answering:)`` goes the
other way, refusing a step in another currency, or an accept of another amount than the latest, rather than changing
it.

## Quick replies and safety tips

Both are the app's own words: the kits ship none. A question a buyer often asks, such as whether the thing is still
for sale, is a quick reply in NamusKitUI's `SuggestionChips` over the field, which sets the draft for the person to
send. A tip on meeting safely is a `Banner` under the listing, in the `banners` slot.
