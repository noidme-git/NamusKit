# A conversation about a thing

Build the chat between two people about one thing, such as an item for sale, a room to rent or a service to book: one
thread for each thing, the thing pinned over the timeline, offers made and answered in it, and quick replies.

## Overview

Every part is a kit part the app composes; the app brings its own words, its things and its rules.

| Need | Parts |
|---|---|
| One thread for each person and thing | ``ConversationRecord/Subject``, in the app's own identifier for the thing; NamusKitMessaging's `ConversationFiling.perSubject` |
| The thing over the timeline | NamusKitUI's `ProductCard` in its list style, in `ConversationTemplate`'s `banners`: its tap opens the thing, its menu holds the app's actions |
| Offers in the timeline | ``MessageItem/offer`` for NamusKitUI's `OfferCard`, answered through the model |
| Making an offer, and countering | NamusKitUI's `offerEntry` sheet, sent through the model |
| Quick replies | NamusKitUI's `SuggestionChips` in the `composer` slot, in the app's own words |
| A notice, such as safety tips | NamusKitUI's `Banner` in the `banners` slot, in the app's own words |
| The app's rules on offers | The model's offer policy, which hides the answers the rules don't allow |

## One thread for each thing

Give each conversation the ``ConversationRecord/Subject`` it's about, in the identifier the app already uses for the
thing, and look a conversation up by the person and the subject together. The app's ``ConversationService`` keeps
them apart; the model shows whichever conversation it's given. A subject travels with the conversation's messages,
so it holds 1 to 128 bytes of UTF-8, and it's an identifier, never a title: the app shows the thing it names.

An app that keeps its conversations with NamusKitMessaging gives its messenger the filing
`ConversationFiling.perSubject` and starts a thread about a thing with the person; filing per person, the default,
keeps everything from a person in one conversation, whatever it's about. An app with its own backend files them in
its own service.

## The screen

`ConversationTemplate` holds the parts: the thing and any notice in its `banners`, pinned over the timeline, each
message through the app's row, and the quick replies over the field in its `composer`.

```swift
import NamusKitChatUI
import NamusKitUI
import SwiftUI

struct ThingConversation: View {
    var model: ConversationModel
    var thing: ProductSummary            // The thing the conversation is about, in the app's own words.
    var thingActions: [MenuAction]       // The app's actions on it, such as marking it sold.
    var quickReplies: [String]           // The app's own words.
    var open: () -> Void                 // Opens the thing's own screen.

    var body: some View {
        ConversationTemplate(items: model.timeline.map(\.id)) { id, _ in
            if let item = model.timeline.first(where: { $0.id == id }) {
                TimelineRow(item: item, model: model)  // The app's row: a message's is the MessageRow below.
            }
        } banners: {
            ProductCard(thing, menuItems: thingActions, onOpen: open) { EmptyView() }
                .productCardStyle(.list)
            Banner("Meet in a public place", systemImage: "shield")  // The app's notice, in its own words.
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
        .task { await model.start() }
        .onDisappear { model.stop() }
    }
}
```

The card's tap opens the thing, and its menu holds the app's actions on it after the card's own; a highlight on the
thing, such as "Sold", says where it stands. A notice the person may close takes `isPresented`.

## Offers

An offer is a run of steps in the conversation: one side makes it with an amount, and the other accepts, counters
with an amount of its own or declines, until one side accepts or declines, the side that named the latest amount
withdraws it, or it lapses. Each step is a message: its ``MessageRecord/Body/offer`` carries a
``MessageRecord/Offer``, and its words are the step's sentence, "Offered ₹4,500" or "Declined the offer", which the
model writes in the person's locale as it sends. So an inbox row, a notification, or an app that can't draw the step
shows what happened.

The model folds the steps it shows with ``OfferProgress``, by turn alone: whose turn it is, the latest amount, and how
the offer ended, its lapse measured on the injected clock while the screen shows it. A make or a counter gets a card,
``MessageItem/offer``; an answer shows as its words. A step out of turn or after the end changes nothing, and the
model logs it by its kind. In a direct conversation, the person's own step that failed to send counts for nothing. In
a group it counts, since it may have reached the offer's other side and missed someone else. From the moment the
person answers until the answer shows, the card offers no answers, so a second tap sends no second step.

The fold covers the messages the model shows, the pages read so far. A counter whose make is on an older page shows
as its words, with no card, and can't be answered until the person scrolls back to the make and its page is read.

```swift
import NamusKitChatUI
import NamusKitUI
import SwiftUI

struct MessageRow: View {
    var item: MessageItem
    var model: ConversationModel
    @State private var isCountering = false

    var body: some View {
        if let offer = item.offer, let id = MessageRecord.Offer.ID(rawValue: offer.id) {
            OfferCard(offer) { step in
                if step == .counter {
                    isCountering = true
                } else {
                    Task { await model.respond(to: id, with: step) }
                }
            }
            .offerEntry(isPresented: $isCountering, step: .counter, currencyCode: offer.price.currencyCode,
                        suggested: offer.price.amount) { amount in
                if let failure = await model.respond(to: id, with: .counter, amount: amount) { throw failure.error }
            }
        } else {
            Text(verbatim: item.text)
        }
    }
}
```

Make an offer from the app's own button, such as one beside the composer, with the same sheet and
``ConversationModel/makeOffer(amount:currencyCode:subject:expirationDate:)``. A step the offer doesn't allow, or one
that names no amount above zero, isn't sent; the model's ``ConversationModel/failure`` says why, with a
``ConversationError``. Both actions hand that failure back too, nil once the step went, so the sheet throws it and
stays open with the amount typed, to send again. A counter can lapse like a make, through
``ConversationModel/respond(to:with:amount:expirationDate:)``'s `expirationDate`.

An offer's steps offer no edit and no delete for everyone, which would rewrite the offer on both sides: a side takes
its amount back by withdrawing it. In a direct conversation, a step that failed to send offers no resend either: a
counter's or an answer's offer card reopens, and the person answers again from it; a make that failed made no offer, so
the person makes it again. No second answer follows the first. In a group, a failed step offers resend, which goes only
to the members it missed and repeats the same step. So a bubble offers Try Again only where
``ConversationModel/actions(for:)`` holds ``MessageAction/resend``, not on a failed status alone.

### The app's rules

Turn-taking is the whole of the kit's rules. An app with more, such as a marketplace that stops counters after a last
round or takes no offer below a floor, passes an offer policy: given the offer as it stands and the person, it returns
the answers the rules allow. The model offers, and sends, only the answers turn-taking gives that the policy allows
too, so a policy hides an answer, never adds one.

```swift
let model = ConversationModel(
    conversationID: chat.id,
    service: conversations,
    people: people,
    offerPolicy: { offer, person in
        offer.bidCount < 4 ? offer.responses(for: person) : offer.responses(for: person).filter { $0 != .counter }
    },
    log: log
)
```

The app's own record of the offer, such as its listing's, stays the authority on what was agreed; the conversation
carries the steps between the phones.

## Quick replies and notices

Quick replies are the app's own words, such as a question a buyer often asks: NamusKitUI's `SuggestionChips` in the
`Composer`'s accessory, over the field, in `ConversationTemplate`'s `composer` slot. Set the
``ConversationModel/draft`` from the one chosen, so the person sends it, and never send one without their tap. A
notice, such as tips on meeting safely, is a `Banner` in the `banners` slot, under the thing, in the app's own words
too.
