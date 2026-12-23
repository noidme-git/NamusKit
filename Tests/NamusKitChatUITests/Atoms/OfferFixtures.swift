import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI

// Offers in one line: a step of an offer as a message that carries it, from the person or someone else.

/// The offer most tests make.
let firstOffer = MessageRecord.Offer.ID(rawValue: "zebra-offer-1")!
/// A second offer, made beside the first.
let secondOffer = MessageRecord.Offer.ID(rawValue: "zebra-offer-2")!

/// A message from `person` that carries a step of `offer`, in history when it was sent, its words the step's name.
///
/// It's the person's own, sent, when `person` is ``you``, and someone else's otherwise.
func offerStep(
    _ step: OfferSummary.Step,
    _ amount: Decimal? = nil,
    by person: TestPerson = asha,
    id identifier: String = UUID().uuidString,
    offer: MessageRecord.Offer.ID = firstOffer,
    currencyCode: String = "INR",
    subject: ConversationRecord.Subject? = nil,
    lapsingAt expiry: TimeInterval? = nil,
    at seconds: TimeInterval = 0,
    in conversation: ConversationRecord.ID = chat.id
) -> MessageRecord {
    let isYours = person.id == you.id
    return MessageRecord(
        key: key(identifier, from: person, in: conversation),
        direction: isYours ? .outgoing : .incoming,
        sentDate: at(seconds),
        body: MessageRecord.Body(
            text: "\(step)",
            offer: MessageRecord.Offer(
                id: offer,
                step: step,
                amount: amount,
                currencyCode: currencyCode,
                subject: subject,
                expirationDate: expiry.map(at)
            )!
        ),
        status: isYours ? .sent : nil
    )
}
