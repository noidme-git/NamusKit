import Foundation
import NamusKitChatUI
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitUI

extension MessageRecord.ID {
    /// The record's identifier of a NamusKitMessaging message: the same text.
    init(_ id: Message.ID) {
        // A message's identifier is 1 to 128 bytes, which a device identifier takes.
        guard let record = MessageRecord.ID(rawValue: id.rawValue) else {
            preconditionFailure("A message's identifier makes a record's")
        }
        self = record
    }
}

extension MessageRecord.Key {
    /// The record's key of a NamusKitMessaging message: its conversation, its author's fingerprint and its identifier.
    init(_ key: Message.Key) {
        self.init(
            conversationID: ConversationRecord.ID(key.conversationID),
            author: PersonID(key.author),
            id: MessageRecord.ID(key.id)
        )
    }
}

extension Message.Key {
    /// The NamusKitMessaging key a record's names; nil for one no NamusKitMessaging message can have.
    init?(_ key: MessageRecord.Key) {
        guard let conversation = Conversation.ID(key.conversationID),
              let author = Fingerprint(key.author),
              let id = Message.ID(rawValue: key.id.rawValue)
        else { return nil }
        self.init(conversationID: conversation, author: author, id: id)
    }
}

extension MessageRecord {
    /// A NamusKitMessaging message as the chat screens read it, in the screens' own identifiers: its author by their
    /// fingerprint's ``PersonID``, its reactions' authors too, its delivery state as the marks it shows, its sent and
    /// history dates as they are, and a part of `offerKind` as the step of an offer it carries.
    init(_ message: Message, offerKind: Message.Part.Kind) {
        self.init(
            key: Key(message.key),
            direction: message.direction == .outgoing ? .outgoing : .incoming,
            sentDate: message.sentDate,
            historyDate: message.historyDate,
            body: Body(message.body, offerKind: offerKind),
            inReplyTo: message.inReplyTo.map(ID.init),
            isEdited: message.isEdited,
            isDeleted: message.isDeleted,
            reactions: message.reactions.map { Reaction(author: PersonID($0.author), emoji: $0.emoji, date: $0.date) },
            status: DeliveryStatus(message),
            isRead: message.isRead
        )
    }
}

extension MessageRecord.Body {
    /// A NamusKitMessaging body as the screens read it. A part of `offerKind` that holds a step of an offer is the
    /// body's ``offer``; one that doesn't, such as a version this kit doesn't read, leaves the words to stand for it.
    /// A part of any other kind stays as it is, for the app to draw.
    init(_ body: Message.Body, offerKind: Message.Part.Kind) {
        let offer = body.part.flatMap { Message.Offer($0, kind: offerKind) }
        let otherPart = body.part.flatMap { part in
            part.kind == offerKind
                ? nil
                : MessageRecord.Part(kind: part.kind.rawValue, version: part.version, payload: part.payload)
        }
        self.init(
            text: body.text,
            attachments: body.attachments.map {
                MessageRecord.Attachment(
                    reference: $0.reference,
                    contentType: $0.contentType,
                    byteCount: $0.byteCount,
                    name: $0.name
                )
            },
            offer: offer.map(MessageRecord.Offer.init),
            part: otherPart
        )
    }
}

extension Message.Body {
    /// The NamusKitMessaging body that sends a record's: its words, its files, and its offer as a part of
    /// `offerKind`, or the app's own part, with the words standing for either.
    ///
    /// - Throws: `MessagingError.malformedPayload` for a body with both an offer and a part, which one message can't
    ///   carry, or a part whose kind or version NamusKitMessaging can't send; `MessagingError.tooLarge` for a part's
    ///   payload larger than it sends.
    init(_ body: MessageRecord.Body, offerKind: Message.Part.Kind) throws {
        let part: Message.Part?
        switch (body.offer, body.part) {
        case (let offer?, nil):
            part = Message.Offer(offer).part(kind: offerKind)
        case (nil, let record?):
            guard record.payload.count <= Message.Part.maximumPayloadByteCount else {
                throw MessagingError.tooLarge
            }
            guard let kind = Message.Part.Kind(rawValue: record.kind),
                  let messaging = Message.Part(kind: kind, version: record.version, payload: record.payload)
            else { throw MessagingError.malformedPayload }
            part = messaging
        case (nil, nil):
            part = nil
        case (.some, .some):
            throw MessagingError.malformedPayload
        }
        self.init(
            text: body.text,
            attachments: body.attachments.map {
                Message.Attachment(
                    reference: $0.reference,
                    contentType: $0.contentType,
                    byteCount: $0.byteCount,
                    name: $0.name
                )
            },
            part: part
        )
    }
}

extension MessageRecord.Offer {
    /// A NamusKitMessaging step of an offer as the screens read it: the same step, case for case.
    init(_ offer: Message.Offer) {
        guard let id = ID(rawValue: offer.id.rawValue),
              let record = MessageRecord.Offer(
                  id: id,
                  step: OfferSummary.Step(offer.step),
                  amount: offer.amount,
                  currencyCode: offer.currencyCode,
                  subject: offer.subject.map(ConversationRecord.Subject.init),
                  expirationDate: offer.expirationDate
              )
        else { preconditionFailure("A step NamusKitMessaging read keeps the rules a record's keeps") }
        self = record
    }
}

extension Message.Offer {
    /// The NamusKitMessaging step of a record's: the same step, case for case.
    init(_ offer: MessageRecord.Offer) {
        guard let id = ID(rawValue: offer.id.rawValue),
              let messaging = Message.Offer(
                  id: id,
                  step: Step(offer.step),
                  amount: offer.amount,
                  currencyCode: offer.currencyCode,
                  subject: offer.subject.map(Conversation.Subject.init),
                  expirationDate: offer.expirationDate
              )
        else { preconditionFailure("A record's step keeps the rules NamusKitMessaging's keeps") }
        self = messaging
    }
}

extension OfferSummary.Step {
    /// The step a NamusKitMessaging step is.
    init(_ step: Message.Offer.Step) {
        switch step {
        case .make: self = .make
        case .counter: self = .counter
        case .accept: self = .accept
        case .decline: self = .decline
        case .withdraw: self = .withdraw
        }
    }
}

extension Message.Offer.Step {
    /// The NamusKitMessaging step a screen's step is.
    init(_ step: OfferSummary.Step) {
        switch step {
        case .make: self = .make
        case .counter: self = .counter
        case .accept: self = .accept
        case .decline: self = .decline
        case .withdraw: self = .withdraw
        }
    }
}

extension DeliveryStatus {
    /// The marks a message sent from here shows, from the delivery state NamusKitMessaging keeps for it as a whole.
    ///
    /// | `Message.deliveryState` | `DeliveryStatus` |
    /// |---|---|
    /// | `queued`, `sending` | `pending` |
    /// | `accepted` | `sent` |
    /// | `delivered` | `delivered` |
    /// | `read` | `read` |
    /// | `failed` | `failed` |
    ///
    /// A group message's state is its least advanced member's. Nil for a message from someone else, for one deleted
    /// for everyone, whose placeholder shows no marks, and for one sent to nobody.
    init?(_ message: Message) {
        guard !message.isDeleted, let state = message.deliveryState else { return nil }
        switch state {
        case .queued, .sending: self = .pending
        case .accepted: self = .sent
        case .delivered: self = .delivered
        case .read: self = .read
        case .failed: self = .failed
        }
    }
}
