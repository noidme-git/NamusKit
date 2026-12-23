# A conversation about a thing

Build the chat between two people about one thing, such as an item for sale, a room to rent or a service to book: one
thread for each thing, the thing pinned over the timeline, offers made and answered in it, and quick replies.

## Overview

Every part is a kit part the app composes; the app brings its own words, its things and its rules.

| Need | Parts |
|---|---|
| One thread for each person and thing | ``ConversationRecord/Subject``, in the app's own identifier for the thing |
| The thing over the timeline | NamusKitUI's `ProductCard` in its list style, in `ConversationTemplate`'s `banners` |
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
model logs it by its kind.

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
                await model.respond(to: id, with: .counter, amount: amount)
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
``ConversationError``.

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

Quick replies are the app's own words, such as a question a buyer often asks: put NamusKitUI's `SuggestionChips` in
`ConversationTemplate`'s `composer` slot, over the composer, and set the ``ConversationModel/draft`` from the one
chosen, or send it with ``ConversationModel/send()``. A notice, such as tips on meeting safely, is a `Banner` in the
`banners` slot, under the thing, in the app's own words too.
